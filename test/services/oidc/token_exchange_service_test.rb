# frozen_string_literal: true

require "test_helper"

class OidcExistingGrantRefreshCoordinatorTest < ActiveSupport::TestCase
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  setup do
    @root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    @client = OidcClientRegistry.find!("core-app-jp")
    @grant = OpAppGrant.create!(
      authentication_epoch: @root.authentication_epoch,
      device_session_id: @root.device_session_id,
      client_token_id: @root.id,
      oidc_client_id: @client.client_id,
      oidc_jti: SecureRandom.uuid,
      oidc_scope: "openid profile",
      oidc_auth_time: Time.current,
      oidc_acr: "aal1",
      oidc_amr: '["pwd"]',
      oidc_nonce: "existing-nonce",
      refresh_token_expires_at: 1.hour.from_now,
    )
    @assertion = OidcClientRegistry::AssertionAuthenticationResult.new(
      authenticated: true, client: @client, step_up_claims_state: :none, step_up_expectation: nil,
    )
  end

  test "a PAR-enabled client reaches authorization-code redemption" do
    code = SecureRandom.urlsafe_base64(32)
    grant_before = @grant.reload.attributes
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: code, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not_predicate result, :success?
    assert_equal "invalid_grant", result.error
    assert_nil result.token_response
    assert_equal grant_before, @grant.reload.attributes
  end

  test "fails for wrong grant_type" do
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "implicit", client_id: @client.client_id, expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_request", result.error
  end

  test "fails for wrong client_secret_credential" do
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
      client_secret: "wrong_secret_credential", expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "fails invalid_client for missing confidential client secret" do
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
      expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "an unregistered content-like client does not enable public token exchange" do
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: "retired-content-client",
      expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "accepts issuer-audience assertion independently of token endpoint URL" do
    endpoint = OidcIssuer.token_endpoint("client")
    assertion = OidcClientAssertionJwt.issue(client_id: @client.client_id, token_url: endpoint)
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: assertion,
      token_endpoint_uri: "#{endpoint}-alt", expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_grant", result.error
  end

  test "rejects reused private_key_jwt client assertion before another exchange" do
    endpoint = OidcIssuer.token_endpoint("client")
    assertion = OidcClientAssertionJwt.issue(client_id: @client.client_id, token_url: endpoint)
    first = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: assertion,
      token_endpoint_uri: endpoint, expected_resource_type: "client",
    )
    second = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "other-unconsumed-code", client_id: @client.client_id,
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: assertion,
      token_endpoint_uri: endpoint, expected_resource_type: "client",
    )

    assert_equal "invalid_grant", first.error
    assert_not second.success?
    assert_equal "invalid_client", second.error
  end

  test "rejects client assertion unless private_key_jwt is explicitly registered" do
    client = Struct.new(:registered_token_endpoint_auth_method, :authorization_response_type, :resource_type).new(
      nil,
      "code", "client",
    )
    result =
      OidcClientRegistry.stub(:find, client) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "rejects private_key_jwt client when client_secret is supplied instead of assertion" do
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
      client_secret: "unexpected-secret", expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "rejects client_secret_post client when an assertion is supplied" do
    client = Struct.new(:registered_token_endpoint_auth_method, :authorization_response_type, :resource_type).new(
      "client_secret_post", "code", "client",
    )
    result =
      OidcClientRegistry.stub(:find, client) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: "unconsumed-code", client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "diagnostic metadata none does not enable public token exchange" do
    client = Struct.new(
      :registered_token_endpoint_auth_method, :metadata_token_endpoint_auth_method, :client_secret,
      :authorization_response_type, :resource_type,
    ).new(nil, "none", nil, "code", "client")
    result =
      OidcClientRegistry.stub(:find, client) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: "unconsumed-code", client_id: "metadata_none_test",
          expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "explicit public client rejects client_secret authentication" do
    client = Struct.new(:registered_token_endpoint_auth_method, :authorization_response_type, :resource_type).new(
      "none", "code", "client",
    )
    result =
      OidcClientRegistry.stub(:find, client) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: "unconsumed-code", client_id: "public_test",
          client_secret: "unexpected-secret", expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "explicit public client rejects client assertion authentication" do
    client = Struct.new(:registered_token_endpoint_auth_method, :authorization_response_type, :resource_type).new(
      "none", "code", "client",
    )
    result =
      OidcClientRegistry.stub(:find, client) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: "unconsumed-code", client_id: "public_test",
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "refresh grant refuses to extend a root with an unbounded expiry" do
    refresh_token = @grant.issue_refresh_token!
    original_digest = @grant.refresh_token_digest
    original_generation = @grant.refresh_generation
    @root.update!(discard_at: Float::INFINITY, purge_eligible_at: Float::INFINITY)
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
    assert_equal original_digest, @grant.reload.refresh_token_digest
    assert_equal original_generation, @grant.refresh_generation
  end

  test "refresh grant preserves the RP refresh token and reissues tokens with the original auth time" do
    authentication_event_at = Time.utc(2026, 1, 2, 3, 4, 5)
    @grant.update!(oidc_auth_time: authentication_event_at)
    initial_refresh = @grant.issue_refresh_token!
    refreshed_result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: initial_refresh, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )
      end

    assert_predicate initial_refresh, :present?
    assert_predicate refreshed_result, :success?
    assert_predicate refreshed_result.token_response[:access_token], :present?
    assert_predicate refreshed_result.token_response[:refresh_token], :present?
    assert_predicate refreshed_result.token_response[:id_token], :present?
    assert_equal initial_refresh, refreshed_result.token_response.fetch(:refresh_token)
    access_payload = AuthenticationTokenService.decode(
      refreshed_result.token_response.fetch(:access_token),
      host: OidcIssuer.host_for_client(@client),
      resource_type: "client",
      issuer: OidcIssuer.for_client(@client),
      audiences: [@client.aud],
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_client(@client),
    )
    id_payload = JWT.decode(refreshed_result.token_response.fetch(:id_token), nil, false).first

    assert_equal authentication_event_at.to_i, access_payload.fetch("auth_time")
    assert_equal authentication_event_at.to_i, id_payload.fetch("auth_time")
    assert_operator access_payload.fetch("iat"), :>, authentication_event_at.to_i
  end

  test "refresh grant narrows the access token scope when requested" do
    refresh_token = @grant.issue_refresh_token!
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"), scope: "openid",
        )
      end

    assert_predicate result, :success?
    access_payload = AuthenticationTokenService.decode(
      result.token_response.fetch(:access_token),
      host: OidcIssuer.host_for_client(@client), resource_type: "client", issuer: OidcIssuer.for_client(@client),
      audiences: [@client.aud], jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_client(@client),
    )

    assert_equal "openid", access_payload.fetch("scope")
    assert_equal refresh_token, result.token_response.fetch(:refresh_token)
  end

  test "refreshed OIDC access id and refresh tokens end by the root session expiry" do
    absolute_expiry = 2.minutes.from_now
    @root.update!(discard_at: absolute_expiry)
    @grant.update!(refresh_token_expires_at: absolute_expiry)
    refresh_token = @grant.issue_refresh_token!
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )
      end

    assert_predicate result, :success?
    access_token = AuthenticationTokenService.decode(
      result.token_response.fetch(:access_token),
      host: OidcIssuer.host_for_client(@client), resource_type: "client", issuer: OidcIssuer.for_client(@client),
      audiences: [@client.aud], jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_client(@client),
    )
    id_token = JWT.decode(result.token_response.fetch(:id_token), nil, false).first

    assert_operator Time.zone.at(access_token.fetch("exp")), :<=, absolute_expiry
    assert_operator Time.zone.at(id_token.fetch("exp")), :<=, absolute_expiry
    assert_operator result.token_response.fetch(:expires_in), :<=, (absolute_expiry - Time.current).to_i
    assert_operator @grant.reload.refresh_token_expires_at, :<=, absolute_expiry
  end

  test "does not fall back to Bearer after a failed established DPoP constraint on refresh" do
    @grant.update!(dpop_jkt: SecureRandom.urlsafe_base64(32, padding: false))
    refresh_token = @grant.issue_refresh_token!
    refresh_digest = @grant.refresh_token_digest
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_dpop_proof", result.error
    assert_nil result.token_response
    assert_equal refresh_digest, @grant.reload.refresh_token_digest
    assert_predicate @grant.dpop_jkt, :present?
  end

  test "refresh grant binds the current DPoP proof when the grant has no stored DPoP binding" do
    refresh_token = @grant.issue_refresh_token!
    refresh_digest = @grant.refresh_token_digest
    proof, presented_jkt = refresh_dpop_proof("client", bind_usage: false, return_jkt: true)
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: proof,
        )
      end

    assert_predicate result, :success?, result.error_description
    claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)

    assert_equal presented_jkt, claims.fetch("cnf").fetch("jkt")
    assert_equal refresh_digest, @grant.reload.refresh_token_digest
    # The grant follows the key that bound the new access token, so the token is usable at UserInfo
    # (adr/dpop-key-rotation-on-refresh.md).
    assert_equal presented_jkt, @grant.dpop_jkt
    assert @grant.matches_access_token_claims?(claims)
  end

  test "refresh grant binds a different valid DPoP proof key to the new access token" do
    bound_key = OpenSSL::PKey::RSA.generate(3072)
    bound_jwk = JWT::JWK.new(bound_key.public_key).export.stringify_keys
    bound_jkt = JitSecurityJwtThumbprintCalculator.calculate(bound_jwk)
    @grant.update!(dpop_jkt: bound_jkt)
    refresh_token = @grant.issue_refresh_token!
    refresh_digest = @grant.refresh_token_digest
    proof, presented_jkt = refresh_dpop_proof("client", bind_usage: false, return_jkt: true)

    assert_not_equal bound_jkt, presented_jkt

    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: proof,
        )
      end

    assert_predicate result, :success?, result.error_description
    claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)

    assert_equal presented_jkt, claims.fetch("cnf").fetch("jkt")
    assert_equal refresh_digest, @grant.reload.refresh_token_digest
    assert_equal presented_jkt, @grant.dpop_jkt
    assert @grant.matches_access_token_claims?(claims)
    old_key_claims = claims.merge("cnf" => { "jkt" => bound_jkt })

    assert_not @grant.matches_access_token_claims?(old_key_claims)
  end

  test "refreshes an operator RP session without changing auth_time" do
    root = OperatorToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    root.update!(authentication_context: "normal")
    client = OidcClientRegistry.find!("core-org-jp")
    authentication_event_at = Time.utc(2026, 1, 2, 3, 4, 5)
    grant = OpOrgGrant.create!(
      authentication_epoch: root.authentication_epoch, operator_token_id: root.id,
      device_session_id: root.device_session_id, oidc_client_id: client.client_id,
      oidc_scope: "openid", oidc_jti: SecureRandom.uuid, oidc_nonce: "existing-nonce", oidc_acr: "aal1",
      oidc_amr: '["pwd"]', oidc_auth_time: authentication_event_at, refresh_token_expires_at: 1.hour.from_now,
    )
    refresh_token = grant.issue_refresh_token!
    assertion = OidcClientRegistry::AssertionAuthenticationResult.new(
      authenticated: true, client: client, step_up_claims_state: :none, step_up_expectation: nil,
    )
    result =
      OidcClientRegistry.stub(:verify_client_assertion, assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("operator"), expected_resource_type: "operator",
          dpop_proof: refresh_dpop_proof("operator", usage: grant),
        )
      end

    assert_predicate result, :success?
    payload = JWT.decode(result.token_response.fetch(:id_token), nil, false).first

    assert_equal authentication_event_at.to_i, payload.fetch("auth_time")
  end

  test "refresh issuance preserves RP token linkage" do
    connection = ClientOidcConnection.create!(
      user_id: 1001, client_id: @client.client_id, scope: "openid profile", last_used_at: 5.minutes.ago,
    )
    @root.update!(oidc_connection: connection)
    previous_last_used_at = connection.last_used_at
    refresh_token = @grant.issue_refresh_token!
    result = OidcRefreshTokenIssuer.call(refresh_token: refresh_token, resource_type: "client")

    assert_predicate result, :success?
    replacement = result.token

    assert_equal @root.id, replacement.client_token_id
    assert_equal @client.client_id, replacement.oidc_client_id
    assert_equal "openid profile", replacement.oidc_scope
    assert_operator connection.reload.last_used_at, :>, previous_last_used_at
  end

  test "refresh issues signed OIDC tokens with issuer public subject and split audiences" do
    refresh_token = @grant.issue_refresh_token!
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )
      end

    assert_predicate result, :success?
    id_claims, id_header = decode_op_id_token_for_test(result.token_response.fetch(:id_token), resource_type: "client")
    access_claims = AuthenticationTokenService.decode(
      result.token_response.fetch(:access_token), host: OidcIssuer.host_for_client(@client), resource_type: "client",
                                                  issuer: OidcIssuer.for_client(@client), audiences: [@client.aud],
                                                  jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_client(@client),
    )
    subject = @root.device_session.subject_public_id

    assert_equal "id-token+jwt", id_header.fetch("typ")
    assert_equal OidcIssuer.for_client(@client), id_claims.fetch("iss")
    assert_equal subject, id_claims.fetch("sub")
    assert_equal [@client.client_id], id_claims.fetch("aud")
    assert_equal @grant.oidc_nonce, id_claims.fetch("nonce")
    assert_equal OidcIssuer.for_client(@client), access_claims.fetch("iss")
    assert_equal subject, access_claims.fetch("sub")
    assert_equal [@client.aud], Array(access_claims.fetch("aud"))
    assert_equal @client.client_id, access_claims.fetch("client_id")
    assert_equal @root.public_id, access_claims.fetch("umx_base_sid")
    assert_equal "openid profile", access_claims.fetch("scope")
    assert_predicate access_claims.fetch("auth_time"), :present?
    issuer_kids =
      JitSecurityJwtRegistry.jwks_for(
        OidcIssuer.jwt_issuer_id_for_resource_type("client"),
      ).fetch(:keys).map { |key| key.fetch("kid") }
    access_header = JitSecurityJwtKeyring.parse_header(result.token_response.fetch(:access_token))

    assert_includes issuer_kids, access_header.fetch("kid")
    assert_includes issuer_kids, id_header.fetch("kid")
  end

  test "explicit public client fails without client_id" do
    result = OidcTokenExchangeCoordinator.call(
      grant_type: "authorization_code", code: "unconsumed-code", client_id: nil, expected_resource_type: "client",
    )

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "retired native Palm clients cannot exchange authorization codes" do
    %w(app-ios-rp app-android-rp).each do |client_id|
      redirect_uri = "https://palm-jp.umaxica.app/oidc/callback"
      result = OidcTokenExchangeCoordinator.call(
        grant_type: "authorization_code", code: SecureRandom.urlsafe_base64(32),
        redirect_uri: redirect_uri, client_id: client_id,
        code_verifier: "a" * 43, expected_resource_type: "client",
      )

      assert_not result.success?, client_id
      assert_equal "invalid_client", result.error, client_id
    end
  end

  test "refresh rejects DPoP proofs bound to another method or endpoint without consuming the grant" do
    private_key = OpenSSL::PKey::RSA.generate(3072)
    jwk = JWT::JWK.new(private_key).export
    @grant.update!(dpop_jkt: JitSecurityJwtThumbprintCalculator.calculate(jwk.stringify_keys))
    refresh_token = @grant.issue_refresh_token!
    original_digest = @grant.refresh_token_digest
    endpoint = OidcIssuer.token_endpoint("client")
    [["GET", endpoint], ["POST", "https://other.example/oauth/token"]].each do |method, uri|
      proof = JWT.encode(
        { "htm" => method, "htu" => uri, "iat" => Time.current.to_i, "jti" => SecureRandom.uuid },
        private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
      )
      result =
        OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
          OidcTokenExchangeCoordinator.call(
            grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
            client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
            dpop_proof: proof, token_endpoint_uri: endpoint, request_method: "POST", expected_resource_type: "client",
          )
        end

      assert_not result.success?
      assert_equal "invalid_dpop_proof", result.error
      assert_equal original_digest, @grant.reload.refresh_token_digest
    end
  end

  test "fails invalid_client for blank configured confidential client secret" do
    client = Struct.new(
      :registered_token_endpoint_auth_method, :client_secret, :authorization_response_type, :resource_type,
    ).new("client_secret_post", "", "code", "client")
    result =
      OidcClientRegistry.stub(:find, client) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "authorization_code", code: "unconsumed-code", client_id: "blank-secret-client",
          client_secret: "", expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_client", result.error
  end

  test "refresh grant fails closed when the RP session has no authentication event" do
    @grant.update!(oidc_auth_time: nil)
    refresh_token = @grant.issue_refresh_token!
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
    assert @grant.reload.refresh_token_digest_matches?(ClientToken.parse_refresh_token(refresh_token).last)
  end

  test "refresh grant rejects a missing refresh token before resolving storage" do
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
  end

  test "refresh grant rejects an unknown refresh token" do
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: "not-a-refresh-token", client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
  end

  test "refresh grant rejects a scope that no longer contains openid" do
    @grant.update!(oidc_scope: "profile")
    refresh_token = @grant.issue_refresh_token!
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
    assert_predicate @grant.reload.refresh_token_digest, :present?
  end

  test "refresh grant rejects empty malformed broadened and openid-free requested scopes" do
    refresh_token = @grant.issue_refresh_token!
    refresh_digest = @grant.refresh_token_digest

    ["", "openid\tprofile", "openid email", "profile"].each do |scope|
      result =
        OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
          OidcTokenExchangeCoordinator.call(
            grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
            client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
            token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
            dpop_proof: refresh_dpop_proof("client"), scope: scope,
          )
        end

      assert_not result.success?, scope.inspect
      assert_equal "invalid_scope", result.error, scope.inspect
      assert_nil result.token_response, scope.inspect
    end

    assert_equal refresh_digest, @grant.reload.refresh_token_digest
  end

  test "refresh exchange maps transient SQL failures to temporarily unavailable" do
    OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
      OidcRefreshTokenIssuer.stub(
        :resolve, ->(**) { raise ActiveRecord::StatementInvalid, "synthetic database failure" },
      ) do
        result = OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: "valid-refresh-token", client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )

        assert_not result.success?
        assert_equal "temporarily_unavailable", result.error
        assert_nil result.token_response
      end
    end
  end

  test "token exchange maps connection failures to temporarily unavailable" do
    OidcClientRegistry.stub(
      :find, ->(*) { raise ActiveRecord::ConnectionNotEstablished, "synthetic connection failure" },
    ) do
      result = OidcTokenExchangeCoordinator.call(
        grant_type: "authorization_code", code: "unused-code", client_id: @client.client_id,
        expected_resource_type: "client",
      )

      assert_not result.success?
      assert_equal "temporarily_unavailable", result.error
      assert_nil result.token_response
    end
  end

  test "token exchange does not rescue programming errors as database failures" do
    errors = [
      NoMethodError.new("synthetic programming failure"),
      ArgumentError.new("synthetic programming failure"),
    ]
    errors.each do |error|
      OidcClientRegistry.stub(:find, @client) do
        OidcClientRegistry.stub(:verify_client_assertion, ->(*, **) { raise error }) do
          assert_raises(error.class) do
            OidcTokenExchangeCoordinator.call(
              grant_type: "authorization_code", code: "unused-code", client_id: @client.client_id,
              client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "assertion",
              token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
            )
          end
        end
      end
    end
  end

  test "refresh grant rejects an inactive root session" do
    refresh_token = @grant.issue_refresh_token!
    @root.update!(discard_at: Time.current)
    result =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
  end

  test "D-25: an unknown verifier for an existing grant and a garbage token revoke nothing" do
    current = @grant.issue_refresh_token!
    public_id, = ClientToken.parse_refresh_token(current)
    forged = ClientToken.build_refresh_token(public_id, SecureRandom.urlsafe_base64(32))
    sibling = OpAppGrant.create!(
      authentication_epoch: @root.authentication_epoch, client_token_id: @root.id,
      device_session_id: @root.device_session_id, oidc_client_id: "warp-app-jp",
      oidc_scope: "openid profile", oidc_jti: SecureRandom.uuid, oidc_nonce: "other-browser",
      refresh_token_expires_at: 1.hour.from_now,
    )
    sibling_refresh = sibling.issue_refresh_token!
    unknown_id = PublicId.generate

    assert_not OpAppGrant.exists?(public_id: unknown_id)
    unknown = ClientToken.build_refresh_token(unknown_id, SecureRandom.urlsafe_base64(32))
    OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
      [forged, "not-a-refresh-token"].each do |invalid|
        rejected = OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: invalid, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )

        assert_equal "invalid_grant", rejected.error
      end
      assert_not_predicate OidcRefreshTokenIssuer.call(refresh_token: unknown, resource_type: "client"), :success?
      assert_nil @grant.reload.revoked_at
      result = OidcTokenExchangeCoordinator.call(
        grant_type: "refresh_token", refresh_token: current, client_id: @client.client_id,
        client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
        token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        dpop_proof: refresh_dpop_proof("client"),
      )

      assert_predicate result, :success?
      assert_nil sibling.reload.revoked_at
      assert_predicate OidcRefreshTokenIssuer.call(
        refresh_token: sibling_refresh, resource_type: "client", client_id: "warp-app-jp",
      ), :success?
    end
  end

  test "refresh grant rejects a different registered client without modifying the grant" do
    refresh_token = @grant.issue_refresh_token!
    other_client = OidcClientRegistry.find!("warp-app-jp")
    other_assertion = OidcClientRegistry::AssertionAuthenticationResult.new(
      authenticated: true, client: other_client, step_up_claims_state: :none, step_up_expectation: nil,
    )
    result =
      OidcClientRegistry.stub(:verify_client_assertion, other_assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: other_client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )
      end

    assert_not result.success?
    assert_equal "invalid_grant", result.error
    follow_up =
      OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
        OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )
      end

    assert_predicate follow_up, :success?
  end

  test "D-25: repeated refreshes preserve the credential" do
    first = @grant.issue_refresh_token!
    OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
      second = OidcTokenExchangeCoordinator.call(
        grant_type: "refresh_token", refresh_token: first, client_id: @client.client_id,
        client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
        token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
        dpop_proof: refresh_dpop_proof("client"),
      )
      third = OidcTokenExchangeCoordinator.call(
        grant_type: "refresh_token", refresh_token: second.token_response.fetch(:refresh_token),
        client_id: @client.client_id, client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
        client_assertion: "verified-assertion", token_endpoint_uri: OidcIssuer.token_endpoint("client"),
        expected_resource_type: "client", dpop_proof: refresh_dpop_proof("client"),
      )

      assert_predicate second, :success?
      assert_predicate third, :success?
      assert_equal first, second.token_response.fetch(:refresh_token)
      assert_equal first, third.token_response.fetch(:refresh_token)
    end
  end

  test "D-25: a previously rotated credential is invalid and does not revoke the current grant" do
    predecessor = @grant.issue_refresh_token!
    current = @grant.rotate_refresh_token!

    OidcClientRegistry.stub(:verify_client_assertion, @assertion) do
      [predecessor, current].each do |refresh_token|
        result = OidcTokenExchangeCoordinator.call(
          grant_type: "refresh_token", refresh_token: refresh_token, client_id: @client.client_id,
          client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, client_assertion: "verified-assertion",
          token_endpoint_uri: OidcIssuer.token_endpoint("client"), expected_resource_type: "client",
          dpop_proof: refresh_dpop_proof("client"),
        )

        if refresh_token == predecessor
          assert_equal "invalid_grant", result.error
        else
          assert_predicate result, :success?
          assert_equal current, result.token_response.fetch(:refresh_token)
        end
      end
    end

    assert_nil @grant.reload.revoked_at
  end

  private

  def refresh_dpop_proof(type, usage: @grant, bind_usage: true, return_jkt: false)
    @refresh_dpop_keys ||= {}.compare_by_identity
    key_info = bind_usage ? @refresh_dpop_keys[usage] : nil
    unless key_info
      key = OpenSSL::PKey::RSA.generate(3072)
      jwk = JWT::JWK.new(key.public_key).export.stringify_keys
      jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      key_info = [key, jwk, jkt]
      if bind_usage
        usage.update!(dpop_jkt: jkt)
        @refresh_dpop_keys[usage] = key_info
      end
    end

    key, jwk, jkt = key_info
    claims = { htm: "POST", htu: OidcIssuer.token_endpoint(type), iat: Time.current.to_i, jti: SecureRandom.uuid }
    proof = JWT.encode(claims, key, "PS256", { typ: "dpop+jwt", jwk: })
    return [proof, jkt] if return_jkt

    proof
  end
end
