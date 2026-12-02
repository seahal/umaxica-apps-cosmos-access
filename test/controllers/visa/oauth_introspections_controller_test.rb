# frozen_string_literal: true

require "test_helper"

class VisaOauthIntrospectionsControllerTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  {
    "client" => ["PUBLIC_VISA_SERVICE_URL", "core-app-jp", "warp-app-jp", ClientToken, OpAppGrant, :client_token_id],
    "operator" => ["PUBLIC_VISA_STAFF_URL", "core-org-jp", "warp-org-jp", OperatorToken, OpOrgGrant,
                   :operator_token_id,],
  }.each do |resource_type, (host_key, client_id, other_client_id, root_model, grant_model, root_key)|
    test "Visa #{resource_type} introspects only the caller's live access and refresh tokens" do
      host! ENV.fetch(host_key)
      https!
      issuer = OidcIssuer.for_resource_type(resource_type)
      endpoint = OidcIssuer.introspection_endpoint(resource_type)
      client = OidcClientRegistry.find!(client_id)
      now = root_model.database_now
      subject = (resource_type == "client") ? "a" * 21 : "A" * 16
      root = root_model.create!(subject_public_id: subject, authentication_epoch: 0, discard_at: now + 1.hour)
      jkt = "a" * 43
      grant = grant_model.create!(
        root_key => root.id, :authentication_epoch => 0, :oidc_client_id => client_id,
        :oidc_jti => SecureRandom.uuid, :oidc_scope => "openid", :refresh_token_expires_at => now + 30.minutes,
        :dpop_jkt => jkt,
      )
      expiry = (now + 3.minutes).to_i
      access_token = AuthenticationTokenService.encode(
        nil, host: OidcIssuer.host_for_resource_type(resource_type), resource_type:,
             base_session_public_id: root.public_id, oidc_sid: grant.public_id, oidc_jti: grant.oidc_jti,
             expires_at: Time.zone.at(expiry), dpop_jkt: jkt, issuer:, audiences: [client.aud], subject:, client_id:,
             jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type), scopes: ["openid"],
      )
      refresh_token = grant.issue_refresh_token!(expires_at: now + 30.minutes, now:)
      body = {
        client_id:,
        client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
        token: access_token,
        token_type_hint: "refresh_token",
      }

      post endpoint, params: body.merge(client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint))

      assert_response :ok
      assert_equal(
        { "active" => true,
          "client_id" => client_id,
          "sub" => subject,
          "exp" => expiry,
          "iat" => response.parsed_body.fetch("iat"),
          "scope" => "openid",
          "token_type" => "DPoP",
          "cnf" => { "jkt" => jkt },
          "iss" => issuer,
          "aud" => [client.aud],
          "sid" => grant.public_id, },
        response.parsed_body,
      )
      assert_operator response.parsed_body.fetch("iat"), :<, expiry
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_nil response.headers["Set-Cookie"]

      fresh_jti_token = AuthenticationTokenService.encode(
        nil, host: OidcIssuer.host_for_resource_type(resource_type), resource_type:,
             base_session_public_id: root.public_id, oidc_sid: grant.public_id, oidc_jti: SecureRandom.uuid,
             expires_at: Time.zone.at(expiry), dpop_jkt: jkt, issuer:, audiences: [client.aud], subject:, client_id:,
             jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type), scopes: ["openid"],
      )
      post endpoint, params: body.merge(
        token: fresh_jti_token, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert response.parsed_body.fetch("active")

      post endpoint, params: body.merge(
        token: refresh_token, token_type_hint: "access_token",
        client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert_equal(
        { "active" => true,
          "client_id" => client_id,
          "sub" => subject,
          "exp" => grant.refresh_token_expires_at.to_i,
          "scope" => "openid",
          "iss" => issuer,
          "sid" => grant.public_id, },
        response.parsed_body,
      )

      post endpoint, params: body.merge(
        client_id: other_client_id,
        client_assertion: OidcClientAssertionJwt.issue(client_id: other_client_id, token_url: endpoint),
      )

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)

      grant.rotate_refresh_token!(expires_at: now + 30.minutes)
      post endpoint, params: body.merge(
        token: refresh_token, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)
      assert_not_predicate grant.reload, :revoked?

      expired_token =
        travel_to(now - 5.minutes) do
          AuthenticationTokenService.encode(
            nil, host: OidcIssuer.host_for_resource_type(resource_type), resource_type:,
                 base_session_public_id: root.public_id, oidc_sid: grant.public_id, oidc_jti: grant.oidc_jti,
                 expires_at: now - 1.second, dpop_jkt: jkt, issuer:, audiences: [client.aud], subject:, client_id:,
                 jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type), scopes: ["openid"],
          )
        end
      post endpoint, params: body.merge(
        token: expired_token, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)
      assert_predicate grant.reload, :active?

      OpAuthorityStopCommitter.stop_grant(
        grant:, cause: "token_revocation", principal_public_id: subject,
        authority_evidence_ref: "introspection-test-grant",
      )
      post endpoint, params: body.merge(client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint))

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)
      assert_predicate root.reload, :active_status?
      post endpoint, params: body.merge(
        token: fresh_jti_token, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)

      stopped_grant = grant_model.create!(
        root_key => root.id, :authentication_epoch => 0, :oidc_client_id => client_id,
        :oidc_jti => SecureRandom.uuid, :oidc_scope => "openid", :refresh_token_expires_at => now + 30.minutes,
      )
      stopped_token = AuthenticationTokenService.encode(
        nil, host: OidcIssuer.host_for_resource_type(resource_type), resource_type:,
             base_session_public_id: root.public_id, oidc_sid: stopped_grant.public_id,
             oidc_jti: stopped_grant.oidc_jti,
             expires_at: Time.zone.at(expiry), dpop_jkt: jkt, issuer:, audiences: [client.aud], subject:, client_id:,
             jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type), scopes: ["openid"],
      )
      OpAuthorityStopCommitter.stop_root(
        root:, cause: "administrative", principal_public_id: subject, authority_evidence_ref: "introspection-test-root",
      )
      post endpoint, params: body.merge(
        token: stopped_token, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)
      assert_predicate root.reload, :revoked?
    end

    test "Visa #{resource_type} requires valid C1 client authentication and conceals invalid tokens" do
      host! ENV.fetch(host_key)
      https!
      client = OidcClientRegistry.find!(client_id)
      endpoint = OidcIssuer.introspection_endpoint(resource_type)
      issuer = OidcIssuer.for_resource_type(resource_type)
      body = { client_id:, client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE, token: "malformed" }
      now = Time.current.to_i
      base_claims = { "iss" => client_id, "sub" => client_id, "iat" => now, "exp" => now + 60 }

      [nil, "invalid", [issuer], OidcIssuer.token_endpoint(resource_type)].each do |invalid|
        assertion =
          if invalid.is_a?(Array) || invalid&.start_with?("https://")
            JitSecurityJwtKeyring.encode(
              base_claims.merge("jti" => SecureRandom.uuid, "aud" => invalid),
              typ: OidcClientAssertionJwt::TOKEN_TYPE, issuer_id: "oidc_client:#{client.jwt_namespace}",
            )
          else
            invalid
          end
        form = assertion ? body.merge(client_assertion: assertion) : body
        post endpoint, params: form

        assert_response :unauthorized
        assert_equal({ "error" => "invalid_client" }, response.parsed_body)
        assert_equal "no-store", response.headers["Cache-Control"]
      end

      valid_assertion = JitSecurityJwtKeyring.encode(
        base_claims.merge("jti" => SecureRandom.uuid, "aud" => issuer),
        typ: OidcClientAssertionJwt::TOKEN_TYPE, issuer_id: "oidc_client:#{client.jwt_namespace}",
      )
      form = body.merge(client_assertion: valid_assertion)
      post endpoint, params: form

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)

      post endpoint, params: form

      assert_response :unauthorized
      assert_equal({ "error" => "invalid_client" }, response.parsed_body)

      unknown = ClientToken.generate_refresh_token(public_id: PublicId.generate).first
      post endpoint, params: body.merge(
        token: unknown, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :ok
      assert_equal({ "active" => false }, response.parsed_body)

      get "/.well-known/openid-configuration"

      assert_response :ok
      assert_equal endpoint, response.parsed_body.fetch("introspection_endpoint")
      assert_equal ["private_key_jwt"], response.parsed_body.fetch("introspection_endpoint_auth_methods_supported")
    end

    test "Visa #{resource_type} introspection closes with the FQDN before using the rate counter" do
      host = ENV.fetch(host_key)
      host!(host)
      https!
      flag = FqdnAvailabilityRegistry.flag_name_for(FqdnAvailabilityRegistry.slot_for(host))
      Flipper.disable(flag)
      Rails.configuration.x.rate_limit.fetch(:store).with(Minitest::Mock.new) do
        post("/oauth/introspect", params: { token: "malformed" }, headers: { "Accept" => "application/json" })
      end

      assert_response :service_unavailable
      assert_equal "fqdn_unavailable", response.parsed_body.fetch("error")
      assert_equal "no-store", response.headers["Cache-Control"]
    ensure
      Flipper.enable(flag) if flag
    end

    test "Visa #{resource_type} introspection rejects malformed request envelopes with no-store" do
      host! ENV.fetch(host_key)
      https!
      headers = { "Content-Type" => "application/x-www-form-urlencoded" }
      post "/oauth/introspect", params: "token=a&token=b", headers: headers

      assert_response :bad_request
      assert_equal "no-store", response.headers["Cache-Control"]

      post "/oauth/introspect?token=in-url", params: "token=a", headers: headers

      assert_response :bad_request
      assert_equal "no-store", response.headers["Cache-Control"]

      post "/oauth/introspect", params: { token: "a" }, as: :json

      assert_response :unsupported_media_type
      assert_equal "no-store", response.headers["Cache-Control"]

      post "/oauth/introspect", params: "token=#{"x" * 32.kilobytes}", headers: headers

      assert_response :content_too_large
      assert_equal "no-store", response.headers["Cache-Control"]
    end

    test "Visa #{resource_type} introspection fails closed on rate-limit denial or failure" do
      host! ENV.fetch(host_key)
      https!
      store = Rails.configuration.x.rate_limit.fetch(:store)
      [11, nil].each do |count|
        counter = Minitest::Mock.new
        counter.expect(:increment, count) { |*| true }
        store.with(counter) do
          post "/oauth/introspect", params: { token: "malformed" }, headers: { "Accept" => "application/json" }
        end

        assert_response(count ? :too_many_requests : :service_unavailable)
        assert_equal "no-store", response.headers["Cache-Control"]
        assert_mock counter
      end
    end
  end
end
