# frozen_string_literal: true

require "test_helper"

class VisaOauthRefreshAfterStopTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(
    client_tokens operator_tokens client_device_sessions operator_device_sessions
    operator_token_binding_methods operator_token_dbsc_statuses
  )

  [
    ["client", ClientToken, OpAppGrant, :client_token_id, "core-app-jp"],
    ["operator", OperatorToken, OpOrgGrant, :operator_token_id, "core-org-jp"],
  ].each do |type, root_model, grant_model, root_key, client_id|
    %i(root fresh_jti legacy_jti).each do |stop_via|
      test "#{type} refuses UserInfo and refresh after authority stops through #{stop_via}" do
        root = root_model.find(ActiveRecord::FixtureSet.identify(:one))
        root.update!(authentication_context: "normal") if type == "operator"
        previous_key = OpenSSL::PKey::RSA.generate(3072)
        previous_jwk = JWT::JWK.new(previous_key.public_key).export.stringify_keys
        previous_thumbprint = JitSecurityJwtThumbprintCalculator.calculate(previous_jwk)
        grant = grant_model.create!(
          root_key => root.id, :device_session_id => root.device_session_id,
          :authentication_epoch => root.authentication_epoch,
          :oidc_client_id => client_id, :oidc_scope => "openid", :oidc_jti => SecureRandom.uuid,
          :oidc_auth_time => Time.current, :oidc_acr => "aal1", :oidc_amr => '["pwd"]',
          :oidc_nonce => "existing-nonce", :refresh_token_expires_at => 1.hour.from_now,
          :dpop_jkt => previous_thumbprint,
        )
        refresh = grant.issue_refresh_token!
        endpoint = OidcIssuer.token_endpoint(type)
        key = previous_key
        jwk = previous_jwk
        host!(URI.parse(endpoint).host)
        https!
        access_tokens = []
        %i(ok bad_request).each do |expected_status|
          if expected_status == :bad_request
            stop_access_authority(stop_via, root:, grant:, access_tokens:, type:, client_id:)
          end
          proof = JWT.encode(
            { htm: "POST", htu: endpoint, iat: Time.current.to_i, jti: SecureRandom.uuid },
            key, "PS256", { typ: "dpop+jwt", jwk: },
          )
          params = {
            grant_type: "refresh_token",
            refresh_token: refresh,
            client_id: client_id,
            client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
            client_assertion: OidcClientAssertionJwt.issue(client_id: client_id, token_url: endpoint),
          }
          post "/oauth/token", params: params, headers: { "DPoP" => proof }

          assert_response expected_status
          if expected_status == :ok
            assert_equal refresh, response.parsed_body.fetch("refresh_token")
            access_token = response.parsed_body.fetch("access_token")
            claims, = JWT.decode(access_token, nil, false)

            assert_equal JitSecurityJwtThumbprintCalculator.calculate(jwk), claims.fetch("cnf").fetch("jkt")
            assert_equal previous_thumbprint, claims.fetch("cnf").fetch("jkt")
            assert_not_equal grant.oidc_jti, claims.fetch("jti")
            access_tokens = [
              access_token,
              JitSecurityJwtKeyring.encode(
                claims.merge("jti" => grant.oidc_jti), typ: "at+jwt",
                                                       issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
              ),
            ]
          else
            assert_equal "invalid_grant", response.parsed_body.fetch("error")
            assert_not response.parsed_body.key?("access_token")
          end

          access_tokens.each do |token|
            request_userinfo(token, type:, key:, jwk:)

            if expected_status == :ok
              assert_response :ok
              assert_equal({ "sub" => root.subject_public_id }, response.parsed_body)
            else
              assert_response :unauthorized
              assert_equal "invalid_token", response.parsed_body.fetch("error")
            end
          end
        end

        assert_equal stop_via != :root, root.reload.currently_usable?
      end
    end
  end

  private

  def stop_access_authority(stop_via, root:, grant:, access_tokens:, type:, client_id:)
    if stop_via == :root
      OpAuthorityStopCommitter.stop_root(
        root:, cause: "browser_logout", principal_public_id: root.subject_public_id,
        authority_evidence_ref: "oauth-refresh-after-stop-test",
      )
      return
    end

    endpoint = OidcIssuer.revocation_endpoint(type)
    token = (stop_via == :fresh_jti) ? access_tokens.first : access_tokens.last
    post(
      endpoint, params: {
        token:,
        client_id:,
        client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
        client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      },
    )

    assert_response :ok
    assert_predicate grant.reload, :revoked?
  end

  def request_userinfo(token, type:, key:, jwk:)
    proof = JWT.encode(
      {
        htm: "GET",
        htu: OidcIssuer.userinfo_endpoint(type),
        iat: Time.current.to_i,
        jti: SecureRandom.uuid,
        ath: Base64.urlsafe_encode64(Digest::SHA256.digest(token), padding: false),
      },
      key, "PS256", { typ: "dpop+jwt", jwk: },
    )
    get("/oauth/userinfo", headers: { "Authorization" => "DPoP #{token}", "DPoP" => proof })
  end
end
