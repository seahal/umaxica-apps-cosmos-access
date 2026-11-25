# frozen_string_literal: true

require "test_helper"

class VisaOpRs256SigningTest < ActiveSupport::TestCase
  RS256_ENV_NAMES = %w(
    JWT_VISA_APP_RS256_ACTIVE_KID JWT_VISA_APP_RS256_PRIVATE_KEY JWT_VISA_APP_RS256_PUBLIC_KEYSET
    JWT_VISA_APP_RS256_REVOKED_KIDS JWT_VISA_ORG_RS256_ACTIVE_KID JWT_VISA_ORG_RS256_PRIVATE_KEY
    JWT_VISA_ORG_RS256_PUBLIC_KEYSET JWT_VISA_ORG_RS256_REVOKED_KIDS
  ).freeze

  setup do
    @original_rs256_env = RS256_ENV_NAMES.index_with { |name| ENV[name] }
    RS256_ENV_NAMES.each { |name| ENV.delete(name) }
    JitSecurityJwtRegistry.reload!
  end

  teardown do
    @original_rs256_env.each do |name, value|
      value.nil? ? ENV.delete(name) : ENV[name] = value
    end
    JitSecurityJwtRegistry.reload!
  end

  test "PS256-only Visa startup remains valid and advertises only PS256" do
    assert_equal ["PS256"], JitSecurityJwtRegistry.supported_id_token_algorithms("client")
    assert_equal ["PS256"], JitSecurityJwtRegistry.supported_id_token_algorithms("operator")
    assert_raises(ArgumentError) { JitSecurityJwtRegistry.supported_id_token_algorithms("visitor") }

    app_kids = JitSecurityJwtJwksService.jwk_set("VISA_APP").fetch(:keys).map { |jwk| jwk.fetch("kid") }

    assert_includes app_kids, JitSecurityJwtRegistry.surface("VISA_APP").current_kid
  end

  test "Visa App and Org each load and publish their own optional RS256 signing key" do
    app_key = OpenSSL::PKey::RSA.generate(3_072)
    org_key = OpenSSL::PKey::RSA.generate(3_072)
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-kid"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(app_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(app_key, kid: "visa-app-rs256-kid", algorithm: "RS256")],
    )
    ENV["JWT_VISA_ORG_RS256_ACTIVE_KID"] = "visa-org-rs256-kid"
    ENV["JWT_VISA_ORG_RS256_PRIVATE_KEY"] = Base64.strict_encode64(org_key.private_to_der)
    ENV["JWT_VISA_ORG_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(org_key, kid: "visa-org-rs256-kid", algorithm: "RS256")],
    )
    JitSecurityJwtRegistry.reload!

    assert_equal ["RS256", "PS256"], JitSecurityJwtRegistry.supported_id_token_algorithms("client")
    assert_equal ["RS256", "PS256"], JitSecurityJwtRegistry.supported_id_token_algorithms("operator")
    assert_equal ["RS256", "PS256"],
                 OidcDiscoveryDocument.for_resource_type("client").fetch(:id_token_signing_alg_values_supported)
    assert_equal ["RS256", "PS256"],
                 OidcDiscoveryDocument.for_resource_type("operator").fetch(:id_token_signing_alg_values_supported)
    assert_equal ["RS256"], JitSecurityJwtRegistry.jwks_for("oidc_rs256:VISA_APP").fetch(:keys).map { |jwk|
      jwk.fetch("alg")
    }
    assert_includes JitSecurityJwtJwksService.jwk_set("VISA_APP").fetch(:keys).map { |jwk| jwk.fetch("alg") },
                    "RS256"
    assert_includes JitSecurityJwtJwksService.jwk_set("VISA_ORG").fetch(:keys).map { |jwk| jwk.fetch("alg") },
                    "RS256"
    assert_equal ["PS256"], JitSecurityJwtJwksService.jwk_set("AUTH_APP").fetch(:keys).map { |jwk|
      jwk.fetch("alg")
    }.uniq
  end

  test "RS256 keyring signing uses the selected Visa key and refuses algorithm fallback" do
    signing_key = OpenSSL::PKey::RSA.generate(3_072)
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-kid"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(signing_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(signing_key, kid: "visa-app-rs256-kid", algorithm: "RS256")],
    )
    JitSecurityJwtRegistry.reload!
    token = JitSecurityJwtKeyring.encode(
      { "sub" => "subject" }, typ: "id-token+jwt", issuer_id: "oidc_rs256:VISA_APP", algorithm: "RS256",
    )
    claims, header = JWT.decode(
      token, signing_key.public_key, true, algorithms: ["RS256"],
    )

    assert_equal "RS256", header.fetch("alg")
    assert_equal "visa-app-rs256-kid", header.fetch("kid")
    assert_equal "subject", claims.fetch("sub")
    assert_raises(JitSecurityJwtRegistry::ConfigurationError) do
      JitSecurityJwtKeyring.encode(
        { "sub" => "subject" }, typ: "id-token+jwt", issuer_id: "surface:VISA_APP", algorithm: "RS256",
      )
    end
    assert_raises(ArgumentError) do
      JitSecurityJwtKeyring.encode(
        { "sub" => "subject" }, typ: "id-token+jwt", issuer_id: "oidc_rs256:VISA_APP", algorithm: "HS256",
      )
    end
  end

  test "one RSA public key cannot be registered for both PS256 and RS256" do
    shared_key = JitSecurityJwtKeyring.private_key_for_active("surface:VISA_APP")
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-shared-ps-rs-key-material"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(shared_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [
        JitSecurityJwtJwk.export_public(
          shared_key, kid: "visa-app-shared-ps-rs-key-material", algorithm: "RS256",
        ),
      ],
    )

    error = assert_raises(JitSecurityJwtRegistry::ConfigurationError) { JitSecurityJwtRegistry.reload! }

    assert_match(/key material reused across algorithms/, error.message)
  end

  test "the registry rejects issuer records without an explicit signing algorithm policy" do
    records = JitSecurityJwtRegistry.issuers.except("surface:VISA_APP")
    visa_app_record = JitSecurityJwtRegistry.surface("VISA_APP")
    records["unexpected:VISA_APP"] = JitSecurityJwtIssuerRecord.new(
      id: "unexpected:VISA_APP",
      namespace: visa_app_record.namespace,
      issuer: visa_app_record.issuer,
      audiences: visa_app_record.audiences,
      current_kid: visa_app_record.current_kid,
      keys: visa_app_record.keys,
      revoked_kids: visa_app_record.revoked_kids,
    )

    error =
      assert_raises(JitSecurityJwtRegistry::ConfigurationError) do
        JitSecurityJwtRegistry.validate!(records)
      end

    assert_match(/unsupported JWT issuer record signing algorithm/, error.message)
  end

  test "an incomplete RS256 configuration fails registry startup" do
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-kid"

    error = assert_raises(JitSecurityJwtRegistry::ConfigurationError) { JitSecurityJwtRegistry.reload! }

    assert_match(/incomplete RS256 OP key configuration/, error.message)
  end

  test "an RS256 public key must match the registered private signing key" do
    signing_key = OpenSSL::PKey::RSA.generate(3_072)
    different_public_key = OpenSSL::PKey::RSA.generate(3_072)
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-kid"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(signing_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [
        JitSecurityJwtJwk.export_public(
          different_public_key, kid: "visa-app-rs256-kid", algorithm: "RS256",
        ),
      ],
    )

    error = assert_raises(JitSecurityJwtRegistry::ConfigurationError) { JitSecurityJwtRegistry.reload! }

    assert_match(/active public JWK does not match active private key/, error.message)
  end

  test "RS256 keys share global kid uniqueness and an active revoked key is rejected" do
    signing_key = OpenSSL::PKey::RSA.generate(3_072)
    duplicate_kid = JitSecurityJwtRegistry.surface("VISA_APP").current_kid
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = duplicate_kid
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(signing_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(signing_key, kid: duplicate_kid, algorithm: "RS256")],
    )

    duplicate_error =
      assert_raises(JitSecurityJwtRegistry::ConfigurationError) do
        JitSecurityJwtRegistry.reload!
      end

    assert_match(/duplicate JWT kid/, duplicate_error.message)

    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-kid"
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [JitSecurityJwtJwk.export_public(signing_key, kid: "visa-app-rs256-kid", algorithm: "RS256")],
    )
    ENV["JWT_VISA_APP_RS256_REVOKED_KIDS"] = "visa-app-rs256-kid"
    revoked_error =
      assert_raises(JitSecurityJwtRegistry::ConfigurationError) do
        JitSecurityJwtRegistry.reload!
      end

    assert_match(/active key "visa-app-rs256-kid" is revoked/, revoked_error.message)
  end

  test "RS256 rotation publishes a grace key and removes it after revocation" do
    active_key = OpenSSL::PKey::RSA.generate(3_072)
    grace_key = OpenSSL::PKey::RSA.generate(3_072)
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-active"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(active_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [
        JitSecurityJwtJwk.export_public(
          active_key, kid: "visa-app-rs256-active", algorithm: "RS256",
        ).merge("state" => "active"),
        JitSecurityJwtJwk.export_public(
          grace_key, kid: "visa-app-rs256-grace", algorithm: "RS256",
        ).merge("state" => "grace"),
      ],
    )
    JitSecurityJwtRegistry.reload!

    published_kids =
      JitSecurityJwtRegistry.jwks_for("oidc_rs256:VISA_APP").fetch(:keys).map do |jwk|
        jwk.fetch("kid")
      end

    assert_includes published_kids, "visa-app-rs256-active"
    assert_includes published_kids, "visa-app-rs256-grace"
    assert_nil JitSecurityJwtRegistry.private_key_for("oidc_rs256:VISA_APP", "visa-app-rs256-grace")
    assert_not_nil JitSecurityJwtRegistry.public_key_for("oidc_rs256:VISA_APP", "visa-app-rs256-grace")

    ENV["JWT_VISA_APP_RS256_REVOKED_KIDS"] = "visa-app-rs256-grace"
    JitSecurityJwtRegistry.reload!

    published_kids =
      JitSecurityJwtRegistry.jwks_for("oidc_rs256:VISA_APP").fetch(:keys).map do |jwk|
        jwk.fetch("kid")
      end

    assert_not_includes published_kids, "visa-app-rs256-grace"
    assert_nil JitSecurityJwtRegistry.public_key_for("oidc_rs256:VISA_APP", "visa-app-rs256-grace")
  end

  test "an RS256 registry permits only one active key" do
    active_key = OpenSSL::PKey::RSA.generate(3_072)
    other_key = OpenSSL::PKey::RSA.generate(3_072)
    ENV["JWT_VISA_APP_RS256_ACTIVE_KID"] = "visa-app-rs256-active"
    ENV["JWT_VISA_APP_RS256_PRIVATE_KEY"] = Base64.strict_encode64(active_key.private_to_der)
    ENV["JWT_VISA_APP_RS256_PUBLIC_KEYSET"] = JSON.generate(
      keys: [
        JitSecurityJwtJwk.export_public(
          active_key, kid: "visa-app-rs256-active", algorithm: "RS256",
        ).merge("state" => "active"),
        JitSecurityJwtJwk.export_public(
          other_key, kid: "visa-app-rs256-other", algorithm: "RS256",
        ).merge("state" => "active"),
      ],
    )

    error = assert_raises(JitSecurityJwtRegistry::ConfigurationError) { JitSecurityJwtRegistry.reload! }

    assert_match(/exactly one active RS256 key/, error.message)
  end
end
