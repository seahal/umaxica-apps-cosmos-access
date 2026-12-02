# typed: false
# frozen_string_literal: true

require "test_helper"

class VisaOpDependentEndpointsUnavailableTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(
    client_tokens operator_tokens client_device_sessions operator_device_sessions
    operator_token_binding_methods operator_token_dbsc_statuses
  )

  test "UserInfo returns only the authenticated subject for active App and Org grants" do
    realms = [
      ["client", ClientToken, ClientDeviceSession, OpAppGrant, :client_token_id, "core-app-jp"],
      ["operator", OperatorToken, OperatorDeviceSession, OpOrgGrant, :operator_token_id, "core-org-jp"],
    ]
    realms.each do |type, roots, devices, grants, root_key, client_id|
      root = roots.find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      device = devices.find(root.device_session_id)
      proof_key = OpenSSL::PKey::RSA.generate(3072)
      jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
      thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      # A DPoP-bound access token is honoured only for a grant bound to the same key (cnf.jkt).
      grant = grants.create!(
        root_key => root.id, :device_session_id => device.id, :authentication_epoch => root.authentication_epoch,
        :oidc_client_id => client_id, :oidc_scope => "openid", :oidc_jti => SecureRandom.uuid,
        :refresh_token_expires_at => 1.minute.from_now, :dpop_jkt => thumbprint,
      )
      client = OidcClientRegistry.find!(client_id)
      host = OidcIssuer.host_for_resource_type(type)
      host!(host)
      https!
      token = AuthenticationTokenService.encode(
        nil, host: host, resource_type: type, session_public_id: root.public_id,
             base_session_public_id: root.public_id, oidc_sid: grant.public_id, oidc_jti: grant.oidc_jti,
             scopes: %w(openid), issuer: OidcIssuer.for_resource_type(type), audiences: [client.aud],
             subject: device.subject_public_id,
             jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type), client_id: client_id,
             expires_at: 5.minutes.from_now, authentication_context: root.strict_authentication_context_value.to_s,
             dpop_jkt: thumbprint,
      )
      get_headers = dpop_headers(proof_key, jwk, token, "GET", "/oauth/userinfo")
      get "/oauth/userinfo", headers: get_headers

      assert_response :ok
      assert_equal({ "sub" => device.subject_public_id }, response.parsed_body)
      assert_includes response.headers.fetch("Cache-Control"), "no-store"
      assert_equal "no-cache", response.headers["Pragma"]
      assert_nil response.headers["Set-Cookie"]

      get "/oauth/userinfo", headers: get_headers

      assert_response :unauthorized
      assert_equal({ "error" => "invalid_token" }, response.parsed_body)
      assert_includes response.headers.fetch("Cache-Control"), "no-store"
      post "/oauth/userinfo", headers: dpop_headers(proof_key, jwk, token, "POST", "/oauth/userinfo")

      assert_response :ok
      assert_equal({ "sub" => device.subject_public_id }, response.parsed_body)
      %i(get post).each do |method|
        headers = dpop_headers(proof_key, jwk, token, method.to_s.upcase, "/oauth/userinfo")
        public_send(method, "/oauth/userinfo", params: { access_token: "extra-token" }, headers:)

        assert_response :bad_request
        assert_equal "invalid_request", response.parsed_body.fetch("error")
        assert_includes response.headers.fetch("Cache-Control"), "no-store"
      end
      other_key = OpenSSL::PKey::RSA.generate(3072)
      other_jwk = JWT::JWK.new(other_key.public_key).export.stringify_keys
      [
        { "Authorization" => "DPoP #{token}" },
        dpop_headers(other_key, other_jwk, token, "GET", "/oauth/userinfo"),
      ].each do |headers|
        get("/oauth/userinfo", headers:)

        assert_response :unauthorized
        assert_equal({ "error" => "invalid_token" }, response.parsed_body)
        assert_includes response.headers.fetch("Cache-Control"), "no-store"
      end
      get "/oauth/userinfo", headers: { "Authorization" => "DPoP invalid" }

      assert_response :unauthorized
      assert_equal 'DPoP error="invalid_token"', response.headers["WWW-Authenticate"]

      writer = grants.connection_class_for_self
      writer.stub(:database_writer_available?, false) do
        get "/oauth/userinfo", headers: dpop_headers(proof_key, jwk, token, "GET", "/oauth/userinfo")

        assert_response :service_unavailable
        assert_equal({ "error" => "temporarily_unavailable" }, response.parsed_body)
        assert_includes response.headers.fetch("Cache-Control"), "no-store"
        assert_nil response.headers["Set-Cookie"]
      end

      deadline = grant.reload.refresh_token_expires_at
      statuses = {
        deadline - Rational(1, 1_000_000) => :ok,
        deadline => :unauthorized,
        deadline + Rational(1, 1_000_000) => :unauthorized,
      }
      statuses.each do |now, status|
        grants.stub(:database_now, now) do
          get "/oauth/userinfo", headers: dpop_headers(proof_key, jwk, token, "GET", "/oauth/userinfo")
        end

        assert_response status
        assert_equal "invalid_token", response.parsed_body.fetch("error") if status == :unauthorized
      end
    end
  end

  test "UserInfo retains missing malformed alternate transport and scope errors" do
    [["client", ClientToken, ClientDeviceSession, "core-app-jp"],
     ["operator", OperatorToken, OperatorDeviceSession, "core-org-jp"],].each do |type, roots, devices, client_id|
      root = roots.find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      device = devices.find(root.device_session_id)
      client = OidcClientRegistry.find!(client_id)
      host = OidcIssuer.host_for_resource_type(type)
      host!(host)
      https!
      proof_key = OpenSSL::PKey::RSA.generate(3072)
      jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
      thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      get "/oauth/userinfo"

      assert_response :unauthorized
      assert_equal "DPoP", response.headers["WWW-Authenticate"]
      get "/oauth/userinfo", params: { access_token: "query-token" }

      assert_response :bad_request
      get "/oauth/userinfo", headers: { "Authorization" => "Bearer invalid" }

      assert_response :unauthorized
      assert_equal 'DPoP error="invalid_token"', response.headers["WWW-Authenticate"]
      get "/oauth/userinfo", headers: { "Authorization" => "Basic invalid" }

      assert_response :unauthorized
      assert_equal 'DPoP error="invalid_token"', response.headers["WWW-Authenticate"]
      token = AuthenticationTokenService.encode(
        nil, host: host, resource_type: type, session_public_id: root.public_id,
             base_session_public_id: root.public_id, oidc_sid: PublicId.generate, oidc_jti: SecureRandom.uuid,
             scopes: %w(profile), issuer: OidcIssuer.for_resource_type(type), audiences: [client.aud],
             subject: device.subject_public_id,
             jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type), client_id: client_id,
             expires_at: 5.minutes.from_now, authentication_context: root.strict_authentication_context_value.to_s,
             dpop_jkt: thumbprint,
      )
      get "/oauth/userinfo", headers: dpop_headers(proof_key, jwk, token, "GET", "/oauth/userinfo")

      assert_response :forbidden
      assert_equal 'DPoP error="insufficient_scope", scope="openid"', response.headers["WWW-Authenticate"]
    end
  end

  test "App and Org sensitive APIs accept one root rotation and refuse a different family" do
    [["client", ClientToken, ClientDeviceSession, OpAppGrant, :client_token_id, "base-app-ww",
      ClientVisaSensitiveAdmission,],
     ["operator", OperatorToken, OperatorDeviceSession, OpOrgGrant, :operator_token_id, "base-org-ww",
      OperatorVisaSensitiveAdmission,],].each do |type, roots, devices, grants, root_key, client_id, admissions|
      root = roots.find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      root.update!(
        refresh_token_family_id: SecureRandom.uuid,
        authentication_event_at: roots.database_now - 90.seconds,
      )
      root.rotate_refresh_token!
      root.update!(refresh_token_generation: 0)
      device = devices.find(root.device_session_id)
      client = OidcClientRegistry.find!(client_id)
      grant = grants.create!(
        root_key => root.id, :device_session_id => device.id, :authentication_epoch => root.authentication_epoch,
        :oidc_client_id => client_id, :oidc_scope => "openid", :oidc_jti => SecureRandom.uuid,
        :refresh_token_expires_at => 1.hour.from_now,
      )
      host = OidcIssuer.host_for_resource_type(type)
      host!(host)
      https!
      proof_key = OpenSSL::PKey::RSA.generate(3072)
      jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
      thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      rotation = roots.rotate_refresh!(presented_refresh_digest: root.refresh_token_digest)

      assert_equal :rotated, rotation.fetch(:status)
      current_root = rotation.fetch(:token)

      assert_equal 1, current_root.refresh_token_generation
      token = sensitive_access_token(type, current_root, grant, client, thumbprint)
      requests = [
        ["/api/v0/sensitive_admissions", {
          rp_session_ref: PublicId.generate,
          rp_session_expires_at: 10.minutes.from_now.iso8601,
          browser_binding_digest: "a" * 64,
          purpose: "passkey_registration",
          provider: "none",
          response_type: "code",
          client_id: client_id,
          redirect_uri: client.redirect_uris.first,
          scope: "openid",
          state: SecureRandom.hex(16),
          nonce: SecureRandom.hex(16),
          code_challenge: "A" * 43,
          code_challenge_method: "S256",
          claims: "{}",
        },],
        ["/api/v0/sensitive_admission_confirmation", {
          admission_ref: PublicId.generate, rp_session_ref: PublicId.generate, browser_binding_digest: "a" * 64,
        },],
      ]
      before = admissions.count
      requests.each do |path, body|
        assertion = OidcClientAssertionJwt.issue(client_id: client_id, token_url: "https://#{host}#{path}")
        post path, params: body,
                   headers: dpop_headers(proof_key, jwk, token, "POST", path).merge("X-Client-Assertion" => assertion)

        assert_response :service_unavailable
        assert_equal "Service unavailable", response.body
        assert_equal before, admissions.count
      end
      path = "/api/v0/sensitive_admission_session"
      assertion = OidcClientAssertionJwt.issue(client_id: client_id, token_url: "https://#{host}#{path}")
      patch path, params: { rp_session_ref: PublicId.generate },
                  headers: dpop_headers(proof_key, jwk, token, "PATCH", path).merge("X-Client-Assertion" => assertion)

      assert_response :service_unavailable
      assert_equal "Service unavailable", response.body
      assert_equal before, admissions.count
      %w(/api/v0/sensitive_admissions /api/v0/sensitive_admission_confirmation).each do |missing_path|
        assertion = OidcClientAssertionJwt.issue(client_id: client_id, token_url: "https://#{host}#{missing_path}")
        headers = dpop_headers(proof_key, jwk, token, "POST", missing_path).merge("X-Client-Assertion" => assertion)
        post missing_path, params: {}, headers: headers

        assert_response :bad_request
        assert_equal "invalid_request", response.parsed_body.fetch("error")
        assert_equal before, admissions.count
      end
      post "/api/v0/sensitive_admissions", params: {}

      assert_response :unauthorized
      assert_equal "invalid_client", response.parsed_body.fetch("error")
      family = current_root.refresh_token_family_id
      current_root.update_columns(refresh_token_family_id: SecureRandom.uuid)
      [*requests.map { |endpoint, body| [:post, endpoint, body] },
       [:patch, path, { rp_session_ref: PublicId.generate }],].each do |method, endpoint, body|
        assertion = OidcClientAssertionJwt.issue(client_id: client_id, token_url: "https://#{host}#{endpoint}")
        headers = dpop_headers(proof_key, jwk, token, method.to_s.upcase, endpoint)
        public_send(method, endpoint, params: body, headers: headers.merge("X-Client-Assertion" => assertion))

        assert_response :unauthorized
        assert_equal "invalid_token", response.parsed_body.fetch("error")
        assert_equal before, admissions.count
      end
      current_root.update_columns(refresh_token_family_id: family)
      OpAuthorityStopCommitter.stop_grant(
        grant: grant, cause: "token_revocation", principal_public_id: device.subject_public_id,
        authority_evidence_ref: "sensitive-api-contract:#{grant.public_id}",
      )
      get "/oauth/userinfo", headers: dpop_headers(proof_key, jwk, token, "GET", "/oauth/userinfo")

      assert_response :unauthorized
      assert_equal "invalid_token", response.parsed_body.fetch("error")
      assertion = OidcClientAssertionJwt.issue(client_id: client_id, token_url: "https://#{host}#{path}")
      patch path, params: { rp_session_ref: PublicId.generate },
                  headers: dpop_headers(proof_key, jwk, token, "PATCH", path).merge("X-Client-Assertion" => assertion)

      assert_response :unauthorized
      assert_equal "invalid_token", response.parsed_body.fetch("error")
      assert_equal before, admissions.count
    end
  end

  private

  def sensitive_access_token(type, root, grant, client, thumbprint)
    AuthenticationTokenService.encode(
      nil, host: host, resource_type: type, session_public_id: root.public_id,
           base_session_public_id: root.public_id, oidc_sid: grant.public_id, oidc_jti: grant.oidc_jti,
           scopes: %w(openid), issuer: OidcIssuer.for_resource_type(type), audiences: [client.aud],
           subject: root.subject_public_id,
           jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type), client_id: grant.oidc_client_id,
           expires_at: 5.minutes.from_now, authentication_context: root.strict_authentication_context_value.to_s,
           dpop_jkt: thumbprint,
    )
  end

  def dpop_headers(key, jwk, token, method, path)
    claims = {
      htm: method,
      htu: "https://#{host}#{path}",
      iat: Time.current.to_i,
      jti: SecureRandom.uuid,
      ath: Base64.urlsafe_encode64(Digest::SHA256.digest(token), padding: false),
    }
    proof = JWT.encode(claims, key, "PS256", { typ: "dpop+jwt", jwk: })
    { "Authorization" => "DPoP #{token}", "DPoP" => proof }
  end
end
