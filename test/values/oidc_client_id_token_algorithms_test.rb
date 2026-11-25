# frozen_string_literal: true

require "test_helper"

class OidcClientIdTokenAlgorithmsTest < ActiveSupport::TestCase
  Participant = Data.define(:client_id, :issuer, :sid)

  test "ID Tokens omit an absent nonce and reject malformed nonce claims when present" do
    client = OidcClientRegistry.find!("base-app-ww")
    issuer = OidcIssuer.for_resource_type("client")
    issuer_id = OidcIssuer.jwt_issuer_id_for_resource_type("client")
    algorithm = client.id_token_signed_response_alg
    now = Time.current.utc
    id_token = OidcIdTokenIssuer.call(
      resource_type: "client", client:, nonce: "", issued_at: now, issuer:,
      subject: PublicId.generate, sid: SecureRandom.uuid, acr: "aal2", amr: ["passkey"], auth_time: now,
    )

    claims = SecurityJwtOidcIdTokenCodec.decode(
      id_token:, client_id: client.client_id, resource_type: "client", jwt_issuer_id: issuer_id, issuer:,
    )

    assert_not claims.key?("nonce")

    payload, = JWT.decode(id_token, nil, false)
    signing_issuer_id = OidcIssuer.jwt_issuer_id_for_id_token(resource_type: "client", algorithm:)
    key = JitSecurityJwtKeyring.private_key_for_active(signing_issuer_id)
    kid = JitSecurityJwtKeyring.active_kid(signing_issuer_id)
    ["", 7].each do |invalid_nonce|
      malformed = JWT.encode(
        payload.merge("nonce" => invalid_nonce), key, algorithm, kid:, typ: SecurityJwtOidcIdTokenCodec::TOKEN_TYPE,
      )

      assert_raises(JWT::DecodeError) do
        SecurityJwtOidcIdTokenCodec.decode(
          id_token: malformed, client_id: client.client_id, resource_type: "client",
          jwt_issuer_id: issuer_id, issuer:,
        )
      end
    end
  end

  test "first-party browser RPs explicitly request PS256 ID Tokens" do
    AuthBoundaryAuthorityMap.first_party_rp_client_ids.each do |client_id|
      assert_equal "PS256", OidcClientRegistry.find!(client_id).id_token_signed_response_alg, client_id
    end
  end

  test "a registered external client with no ID Token algorithm defaults to RS256" do
    rs256_env_names = %w(
      JWT_VISA_APP_RS256_ACTIVE_KID JWT_VISA_APP_RS256_PRIVATE_KEY JWT_VISA_APP_RS256_PUBLIC_KEYSET
      JWT_VISA_APP_RS256_REVOKED_KIDS JWT_VISA_ORG_RS256_ACTIVE_KID JWT_VISA_ORG_RS256_PRIVATE_KEY
      JWT_VISA_ORG_RS256_PUBLIC_KEYSET JWT_VISA_ORG_RS256_REVOKED_KIDS
    )
    original_rs256_env = rs256_env_names.index_with { |name| ENV[name] }
    previous_cache = OidcClientRegistry::CLIENTS_CACHE.get
    external_clients = {
      "external-rs256-app" => {
        redirect_uris_by_realm: { "client" => ["https://rp.example/oidc/callback"] },
        post_logout_redirect_uris: [],
        aud: "external-rs256-app",
        resource_type: "client",
        name: "External RS256 App",
        allowed_scopes: %w(openid profile),
        token_endpoint_auth_method: "private_key_jwt",
        jwt_namespace: "CORE_APP_JP",
      },
    }

    begin
      rs256_env_names.each { |name| ENV.delete(name) }
      JitSecurityJwtRegistry.reload!
      OidcClientStoresStaticClientStore.stub(:clients, external_clients) do
        OidcClientRegistry::CLIENTS_CACHE.set(nil)
        client = OidcClientRegistry.find!("external-rs256-app")

        assert_equal "RS256", client.id_token_signed_response_alg
        assert_raises(JitSecurityJwtRegistry::ConfigurationError) do
          OidcIdTokenIssuer.call(
            resource_type: "client",
            client: client,
            nonce: "external-nonce",
            issuer: OidcIssuer.for_resource_type("client"),
            subject: PublicId.generate,
            sid: SecureRandom.uuid,
            acr: "aal1",
            amr: ["pwd"],
            auth_time: Time.current,
          )
        end
      end
    ensure
      original_rs256_env.each do |name, value|
        value.nil? ? ENV.delete(name) : ENV[name] = value
      end
      OidcClientRegistry::CLIENTS_CACHE.set(previous_cache)
      JitSecurityJwtRegistry.reload!
    end
  end

  test "an external client cannot register an unsupported ID Token algorithm" do
    previous_cache = OidcClientRegistry::CLIENTS_CACHE.get
    external_clients = {
      "external-invalid-alg" => {
        redirect_uris_by_realm: { "client" => ["https://rp.example/oidc/callback"] },
        post_logout_redirect_uris: [],
        aud: "external-invalid-alg",
        resource_type: "client",
        name: "External Invalid Algorithm",
        allowed_scopes: %w(openid),
        token_endpoint_auth_method: "private_key_jwt",
        jwt_namespace: "CORE_APP_JP",
        id_token_signed_response_alg: "HS256",
      },
    }

    begin
      OidcClientStoresStaticClientStore.stub(:clients, external_clients) do
        OidcClientRegistry::CLIENTS_CACHE.set(nil)

        assert_raises(OidcClientRegistry::ClientAuthenticationConfigurationError) do
          OidcClientRegistry.find!("external-invalid-alg")
        end
      end
    ensure
      OidcClientRegistry::CLIENTS_CACHE.set(previous_cache)
    end
  end

  test "external App and Org ID and Logout Tokens use the registered RS256 policy" do
    env_names = %w(
      JWT_VISA_APP_RS256_ACTIVE_KID JWT_VISA_APP_RS256_PRIVATE_KEY JWT_VISA_APP_RS256_PUBLIC_KEYSET
      JWT_VISA_APP_RS256_REVOKED_KIDS JWT_VISA_ORG_RS256_ACTIVE_KID JWT_VISA_ORG_RS256_PRIVATE_KEY
      JWT_VISA_ORG_RS256_PUBLIC_KEYSET JWT_VISA_ORG_RS256_REVOKED_KIDS
    )
    original_env = env_names.index_with { |name| ENV[name] }
    previous_cache = OidcClientRegistry::CLIENTS_CACHE.get
    app_key = OpenSSL::PKey::RSA.generate(3_072)
    org_key = OpenSSL::PKey::RSA.generate(3_072)
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-external-rs256"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(app_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(app_key, kid: "visa-app-external-rs256", algorithm: "RS256")],
    )
    ENV["JWT_VISA_ORG_RS256_ACTIVE_KID"] = "visa-org-external-rs256"
    ENV["JWT_VISA_ORG_RS256_PRIVATE_KEY"] = Base64.strict_encode64(org_key.private_to_der)
    ENV["JWT_VISA_ORG_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(org_key, kid: "visa-org-external-rs256", algorithm: "RS256")],
    )
    JitSecurityJwtRegistry.reload!
    external_clients = {
      "external-rs256-app" => {
        redirect_uris_by_realm: { "client" => ["https://app-rp.example/oidc/callback"] },
        post_logout_redirect_uris: [],
        aud: "external-rs256-app",
        resource_type: "client",
        name: "External RS256 App",
        allowed_scopes: %w(openid profile),
        token_endpoint_auth_method: "private_key_jwt",
        jwt_namespace: "CORE_APP_JP",
      },
      "external-rs256-org" => {
        redirect_uris_by_realm: { "operator" => ["https://org-rp.example/oidc/callback"] },
        post_logout_redirect_uris: [],
        aud: "external-rs256-org",
        resource_type: "operator",
        name: "External RS256 Org",
        allowed_scopes: %w(openid profile),
        token_endpoint_auth_method: "private_key_jwt",
        jwt_namespace: "CORE_ORG_JP",
      },
    }

    begin
      OidcClientStoresStaticClientStore.stub(:clients, external_clients) do
        OidcClientRegistry::CLIENTS_CACHE.set(nil)
        issued_tokens = {}
        { "external-rs256-app" => "client", "external-rs256-org" => "operator" }.each do |client_id, resource_type|
          client = OidcClientRegistry.find!(client_id)
          issuer = OidcIssuer.for_resource_type(resource_type)
          sid = SecureRandom.uuid
          id_token = OidcIdTokenIssuer.call(
            resource_type: resource_type,
            client: client,
            nonce: "external-nonce",
            issuer: issuer,
            subject: PublicId.generate,
            sid: sid,
            acr: "aal1",
            amr: ["pwd"],
            auth_time: Time.current,
          )
          id_header = JitSecurityJwtKeyring.parse_header(id_token)
          issued_tokens[client_id] = id_token

          assert_equal "RS256", id_header.fetch("alg"), client_id
          assert_raises(JWT::DecodeError, "#{client_id} must reject RS256 when PS256 is expected") do
            SecurityJwtOidcIdTokenCodec.decode(
              id_token: id_token,
              client_id: client_id,
              resource_type: resource_type,
              jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
              issuer: issuer,
              algorithm: "PS256",
            )
          end
          assert_raises(JWT::DecodeError, "#{client_id} must default to PS256 for decoding") do
            SecurityJwtOidcIdTokenCodec.decode(
              id_token: id_token,
              client_id: client_id,
              resource_type: resource_type,
              jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
              issuer: issuer,
            )
          end
          id_claims = SecurityJwtOidcIdTokenCodec.decode(
            id_token: id_token,
            client_id: client_id,
            resource_type: resource_type,
            jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
            issuer: issuer,
            algorithm: "RS256",
          )

          assert_equal client_id, id_claims.fetch("aud").sole, client_id
          assert_equal "external-nonce", id_claims.fetch("nonce"), client_id

          realm = (resource_type == "client") ? "app" : "org"
          logout_token = OpLogoutTokenIssuer.call(
            participant: Participant.new(client_id:, issuer:, sid:),
            realm: realm,
          )
          logout_header = JitSecurityJwtKeyring.parse_header(logout_token)

          assert_equal "RS256", logout_header.fetch("alg"), client_id
          logout_issuer_id = OidcIssuer.jwt_issuer_id_for_id_token(
            resource_type: resource_type,
            algorithm: "RS256",
          )
          logout_claims, = JWT.decode(
            logout_token,
            JitSecurityJwtRegistry.public_key_for(logout_issuer_id, logout_header.fetch("kid")),
            true,
            algorithms: ["RS256"],
          )

          assert_equal [client_id], logout_claims.fetch("aud"), client_id
          assert_equal sid, logout_claims.fetch("sid"), client_id
          assert_equal({ OpLogoutTokenIssuer::EVENT => {} }, logout_claims.fetch("events"), client_id)

          id_payload, = JWT.decode(id_token, nil, false)
          wrong_signature_key = (resource_type == "client") ? org_key : app_key
          wrong_signature_token = JWT.encode(
            id_payload,
            wrong_signature_key,
            "RS256",
            kid: id_header.fetch("kid"),
            typ: SecurityJwtOidcIdTokenCodec::TOKEN_TYPE,
          )
          assert_raises(JWT::DecodeError, client_id) do
            SecurityJwtOidcIdTokenCodec.decode(
              id_token: wrong_signature_token,
              client_id: client_id,
              resource_type: resource_type,
              jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
              issuer: issuer,
              algorithm: "RS256",
            )
          end

          unknown_kid_token = JWT.encode(
            id_payload,
            (resource_type == "client") ? app_key : org_key,
            "RS256",
            kid: "unknown-rs256-kid",
            typ: SecurityJwtOidcIdTokenCodec::TOKEN_TYPE,
          )
          assert_raises(JWT::DecodeError, client_id) do
            SecurityJwtOidcIdTokenCodec.decode(
              id_token: unknown_kid_token,
              client_id: client_id,
              resource_type: resource_type,
              jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
              issuer: issuer,
              algorithm: "RS256",
            )
          end

          ps256_key = JitSecurityJwtKeyring.private_key_for_active(
            OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          )
          ps256_token = JWT.encode(
            id_payload,
            ps256_key,
            "PS256",
            kid: JitSecurityJwtKeyring.active_kid(OidcIssuer.jwt_issuer_id_for_resource_type(resource_type)),
            typ: SecurityJwtOidcIdTokenCodec::TOKEN_TYPE,
          )
          assert_raises(JWT::DecodeError, client_id) do
            SecurityJwtOidcIdTokenCodec.decode(
              id_token: ps256_token,
              client_id: client_id,
              resource_type: resource_type,
              jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
              issuer: issuer,
              algorithm: "PS256",
            )
          end
        end

        invalid_header = Base64.urlsafe_encode64(
          JSON.generate(alg: "none", typ: SecurityJwtOidcIdTokenCodec::TOKEN_TYPE),
          padding: false,
        )
        invalid_payload = Base64.urlsafe_encode64(
          JSON.generate(JWT.decode(issued_tokens.fetch("external-rs256-app"), nil, false).first),
          padding: false,
        )
        assert_raises(JWT::DecodeError) do
          SecurityJwtOidcIdTokenCodec.decode(
            id_token: "#{invalid_header}.#{invalid_payload}.",
            client_id: "external-rs256-app",
            resource_type: "client",
            jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
            issuer: OidcIssuer.for_resource_type("client"),
          )
        end
        ["HS256", "ES256"].each do |algorithm|
          unsupported_header = Base64.urlsafe_encode64(
            JSON.generate(alg: algorithm, typ: SecurityJwtOidcIdTokenCodec::TOKEN_TYPE),
            padding: false,
          )
          assert_raises(JWT::DecodeError, algorithm) do
            SecurityJwtOidcIdTokenCodec.decode(
              id_token: "#{unsupported_header}.#{invalid_payload}.arbitrary-signature",
              client_id: "external-rs256-app",
              resource_type: "client",
              jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
              issuer: OidcIssuer.for_resource_type("client"),
            )
          end
        end

        assert_raises(JWT::DecodeError) do
          SecurityJwtOidcIdTokenCodec.decode(
            id_token: issued_tokens.fetch("external-rs256-app"),
            client_id: "external-rs256-org",
            resource_type: "operator",
            jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("operator"),
            issuer: OidcIssuer.for_resource_type("operator"),
            algorithm: "RS256",
          )
        end
      end
    ensure
      env_names.each do |name|
        value = original_env.fetch(name)
        value.nil? ? ENV.delete(name) : ENV[name] = value
      end
      OidcClientRegistry::CLIENTS_CACHE.set(previous_cache)
      JitSecurityJwtRegistry.reload!
    end
  end

  test "an ID Token signed by a grace RS256 key verifies until that key is revoked" do
    env_names = %w(
      JWT_VISA_APP_RS256_ACTIVE_KID JWT_VISA_APP_RS256_PRIVATE_KEY JWT_VISA_APP_RS256_PUBLIC_KEYSET
      JWT_VISA_APP_RS256_REVOKED_KIDS
    )
    original_env = env_names.index_with { |name| ENV[name] }
    previous_cache = OidcClientRegistry::CLIENTS_CACHE.get
    old_key = OpenSSL::PKey::RSA.generate(3_072)
    current_key = OpenSSL::PKey::RSA.generate(3_072)
    external_clients = {
      "external-rs256-rotation-app" => {
        redirect_uris_by_realm: { "client" => ["https://rp.example/oidc/callback"] },
        post_logout_redirect_uris: [],
        aud: "external-rs256-rotation-app",
        resource_type: "client",
        name: "External RS256 Rotation App",
        allowed_scopes: %w(openid profile),
        token_endpoint_auth_method: "private_key_jwt",
        jwt_namespace: "CORE_APP_JP",
      },
    }

    begin
      env_names.each { |name| ENV.delete(name) }
      ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-old"
      ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(old_key.private_to_der)
      ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
        keys: [JitSecurityJwtJwk.export_public(old_key, kid: "visa-app-rs256-old", algorithm: "RS256")],
      )
      JitSecurityJwtRegistry.reload!

      OidcClientStoresStaticClientStore.stub(:clients, external_clients) do
        OidcClientRegistry::CLIENTS_CACHE.set(nil)
        client = OidcClientRegistry.find!("external-rs256-rotation-app")
        issuer = OidcIssuer.for_resource_type("client")
        sid = SecureRandom.uuid
        id_token = OidcIdTokenIssuer.call(
          resource_type: "client",
          client: client,
          nonce: "rotation-nonce",
          issuer: issuer,
          subject: PublicId.generate,
          sid: sid,
          acr: "aal1",
          amr: ["pwd"],
          auth_time: Time.current,
        )

        ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-current"
        ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(current_key.private_to_der)
        ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
          keys: [
            JitSecurityJwtJwk.export_public(
              current_key, kid: "visa-app-rs256-current", algorithm: "RS256",
            ).merge("state" => "active"),
            JitSecurityJwtJwk.export_public(
              old_key, kid: "visa-app-rs256-old", algorithm: "RS256",
            ).merge("state" => "grace"),
          ],
        )
        JitSecurityJwtRegistry.reload!

        claims = SecurityJwtOidcIdTokenCodec.decode(
          id_token: id_token,
          client_id: client.client_id,
          resource_type: "client",
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
          issuer: issuer,
          algorithm: "RS256",
        )

        assert_equal sid, claims.fetch("sid")

        ENV["JWT_VISA_APP_RS256_REVOKED_KIDS"] = "visa-app-rs256-old"
        JitSecurityJwtRegistry.reload!

        assert_raises(JWT::DecodeError) do
          SecurityJwtOidcIdTokenCodec.decode(
            id_token: id_token,
            client_id: client.client_id,
            resource_type: "client",
            jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
            issuer: issuer,
            algorithm: "RS256",
          )
        end
      end
    ensure
      env_names.each do |name|
        value = original_env.fetch(name)
        value.nil? ? ENV.delete(name) : ENV[name] = value
      end
      OidcClientRegistry::CLIENTS_CACHE.set(previous_cache)
      JitSecurityJwtRegistry.reload!
    end
  end
end
