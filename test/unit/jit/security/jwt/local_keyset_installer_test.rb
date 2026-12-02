# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"
require "jit_security_jwt_local_keyset_installer"

module Jit
  module Security
    module Jwt
      class LocalKeysetInstallerTest < ActiveSupport::TestCase
        self.fixture_table_names = []

        setup do
          @store_path = Rails.root.join("tmp/tests/local_jwt_keysets_#{SecureRandom.hex(8)}.json")
          @env_keys = local_jwt_env_keys
          @previous = @env_keys.index_with { |key| ENV[key] }
          @original_issuers = JitSecurityJwtRegistry.instance_variable_get(:@issuers)
          clear_local_jwt_env!
        end

        teardown do
          JitSecurityJwtRegistry.instance_variable_set(:@issuers, @original_issuers)
          @previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
          FileUtils.rm_f(@store_path)
        end

        test "partial keyset env is repaired from local store as one matching set" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          original_private_keyset = ENV.fetch("AUTH_JWT_PRIVATE_KEYSET")
          original_public_keyset = ENV.fetch("AUTH_JWT_PUBLIC_KEYSET")

          ENV["AUTH_JWT_PRIVATE_KEYSET"] = nil

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal original_private_keyset, ENV["AUTH_JWT_PRIVATE_KEYSET"]
          assert_equal original_public_keyset, ENV["AUTH_JWT_PUBLIC_KEYSET"]
        end

        test "partial surface env is repaired from local store as one matching set" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          original_private_key = ENV.fetch("JWT_AUTH_APP_PRIVATE_KEY")
          original_public_keyset = ENV.fetch("JWT_AUTH_APP_PUBLIC_KEYSET")

          ENV["JWT_AUTH_APP_PRIVATE_KEY"] = nil

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal original_private_key, ENV["JWT_AUTH_APP_PRIVATE_KEY"]
          assert_equal original_public_keyset, ENV["JWT_AUTH_APP_PUBLIC_KEYSET"]
          JitSecurityJwtRegistry.reload!

          assert JitSecurityJwtRegistry.private_key_for("surface:AUTH_APP")
          assert JitSecurityJwtRegistry.public_key_for("surface:AUTH_APP", ENV.fetch("JWT_AUTH_APP_ACTIVE_KID"))
        end

        test "Org Base public key pin survives local private-key setup" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          prefix = "OIDC_CLIENT_BASE_RP_ORG_WW"
          # The installer leaves ENV unset when credentials already pin this keyset, so read it
          # through the same key source the installer consults.
          keyset = JSON.parse(JitSecurityJwtKeySource.new.value("#{prefix}_PUBLIC_KEYSET"))
          alias_key = keyset.fetch("keys").first.merge("kid" => "fixture-governance-base-org-ww")
          keyset.fetch("keys") << alias_key
          pinned = JSON.generate(keyset)
          ENV["#{prefix}_PUBLIC_KEYSET"] = pinned
          ENV.delete("#{prefix}_PRIVATE_KEY")

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal pinned, ENV.fetch("#{prefix}_PUBLIC_KEYSET")
          JitSecurityJwtRegistry.reload!

          assert JitSecurityJwtRegistry.public_key_for("oidc_client:BASE_RP_ORG_WW", alias_key.fetch("kid"))
        end

        test "partial oidc client env is repaired from local store as one matching set" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          original_private_key = ENV.fetch("OIDC_CLIENT_ACME_APP_PRIVATE_KEY")
          original_public_keyset = ENV.fetch("OIDC_CLIENT_ACME_APP_PUBLIC_KEYSET")

          ENV["OIDC_CLIENT_ACME_APP_PRIVATE_KEY"] = nil

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal original_private_key, ENV["OIDC_CLIENT_ACME_APP_PRIVATE_KEY"]
          assert_equal original_public_keyset, ENV["OIDC_CLIENT_ACME_APP_PUBLIC_KEYSET"]
          JitSecurityJwtRegistry.reload!

          assert JitSecurityJwtRegistry.private_key_for("oidc_client:ACME_APP")
          assert JitSecurityJwtRegistry.public_key_for(
            "oidc_client:ACME_APP",
            ENV.fetch("OIDC_CLIENT_ACME_APP_ACTIVE_KID"),
          )
        end

        test "install writes all local issuers to ignored tmp store" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          store = JSON.parse(File.read(@store_path))
          expected_keys =
            %w(AUTH) +
            JitSecurityJwtRegistry::SURFACE_NAMESPACES.map { |namespace| "JWT_#{namespace}" } +
            JitSecurityJwtRegistry::OIDC_CLIENT_NAMESPACES.map { |namespace| "OIDC_CLIENT_#{namespace}" }

          assert_equal expected_keys.sort, store.keys.sort
          assert_equal 0o600, File.stat(@store_path).mode & 0o777
        end

        test "install writes only public jwk material to local public keysets" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          store = JSON.parse(File.read(@store_path))
          public_keysets = [
            JSON.parse(store.fetch("AUTH").fetch("public_keyset")),
          ]
          JitSecurityJwtRegistry::SURFACE_NAMESPACES.each do |namespace|
            public_keysets << JSON.parse(store.fetch("JWT_#{namespace}").fetch("public_keyset"))
          end
          JitSecurityJwtRegistry::OIDC_CLIENT_NAMESPACES.each do |namespace|
            public_keysets << JSON.parse(store.fetch("OIDC_CLIENT_#{namespace}").fetch("public_keyset"))
          end

          public_keysets.each do |keyset|
            keyset.fetch("keys").each do |jwk|
              assert_empty JitSecurityJwtJwk::PRIVATE_FIELDS & jwk.keys
              assert_equal "RSA", jwk.fetch("kty")
              assert_equal "PS256", jwk.fetch("alg")
              assert_equal "sig", jwk.fetch("use")
            end
          end
        end

        test "malformed local store is regenerated into usable keys" do
          FileUtils.mkdir_p(File.dirname(@store_path))
          File.write(@store_path, "not-json")

          logged = []
          Rails.logger.stub(:warn, ->(message) { logged << message }) do
            JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          end
          JitSecurityJwtRegistry.reload!

          assert(logged.any? { |message| message.include?("jwt.local_keyset_store.malformed") })
          assert JitSecurityJwtRegistry.private_key_for("auth")
          assert JitSecurityJwtRegistry.public_key_for("auth", ENV.fetch("AUTH_JWT_ACTIVE_KID"))
        end

        test "the local store replaces ES384 keysets with new PS256 RSA keys" do
          legacy_key = OpenSSL::PKey::EC.generate("secp384r1")
          legacy_kid = "test-auth-es384-a"
          legacy_jwk = JWT::JWK.new(legacy_key, kid: legacy_kid).export.stringify_keys
            .except(*JitSecurityJwtJwk::PRIVATE_FIELDS).merge("alg" => "ES384", "use" => "sig", "state" => "active")
          FileUtils.mkdir_p(File.dirname(@store_path))
          File.write(
            @store_path,
            JSON.generate(
              "AUTH" => {
                "active_kid" => legacy_kid,
                "private_keyset" => JSON.generate(legacy_kid => Base64.strict_encode64(legacy_key.private_to_der)),
                "public_keyset" => JSON.generate(keys: [legacy_jwk]),
              },
            ),
          )

          warnings = []
          Rails.logger.stub(:warn, ->(message) { warnings << message }) do
            JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          end
          stored_auth = JSON.parse(File.read(@store_path)).fetch("AUTH")
          current_kid = stored_auth.fetch("active_kid")
          current_key = JitSecurityJwtKeyMaterial.parse_private_keyset(stored_auth.fetch("private_keyset"))
            .fetch(current_kid)
          current_jwk = JSON.parse(stored_auth.fetch("public_keyset")).fetch("keys").first

          assert_equal "test-auth-ps256-a", current_kid
          assert_kind_of OpenSSL::PKey::RSA, current_key
          assert_equal "RSA", current_jwk.fetch("kty")
          assert_equal "PS256", current_jwk.fetch("alg")
          assert warnings.any? { |message| message.include?("stored keyset is not PS256 RSA-3072") }
        end

        test "generating fresh local keys warns that prior tokens will fail verification" do
          warnings = []
          Rails.logger.stub(:warn, ->(message) { warnings << message }) do
            JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          end

          regenerated = warnings.select { |message| message.include?("jwt.local_keyset.regenerated") }

          assert_predicate regenerated, :present?,
                           "first install with no store should warn that local keys were minted"
          assert(regenerated.any? { |message| message.include?("AUTH") })
          assert(regenerated.all? { |message| message.include?("will fail verification") })
        end

        test "reinstalling from an existing store does not warn about regeneration" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          clear_local_jwt_env!
          warnings = []
          Rails.logger.stub(:warn, ->(message) { warnings << message }) do
            JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          end

          assert_empty warnings.select { |message| message.include?("jwt.local_keyset.regenerated") },
                       "reusing persisted keys must not look like a key rotation"
        end

        test "a surface signing key preset in ENV is refused instead of being used as a local Jump key" do
          foreign = OpenSSL::PKey::EC.generate("secp384r1")
          ENV["JWT_AUTH_APP_PRIVATE_KEY"] = Base64.strict_encode64(foreign.to_der)

          error =
            assert_raises(ArgumentError) do
              JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
            end

          assert_match(/JWT_AUTH_APP_PRIVATE_KEY must not be set/, error.message)
          assert_not_includes error.message, ENV.fetch("JWT_AUTH_APP_PRIVATE_KEY")
        end

        test "a surface kid preset in ENV is refused even when a store already exists" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          ENV["JWT_VISA_APP_ACTIVE_KID"] = "production-visa-app-ps256-a"

          assert_raises(ArgumentError) do
            JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          end
        end

        test "a restart reuses the persisted surface Jump key from the local store" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          kid = ENV.fetch("JWT_AUTH_APP_ACTIVE_KID")
          private_key = ENV.fetch("JWT_AUTH_APP_PRIVATE_KEY")
          clear_local_jwt_env!

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal kid, ENV.fetch("JWT_AUTH_APP_ACTIVE_KID")
          assert_equal private_key, ENV.fetch("JWT_AUTH_APP_PRIVATE_KEY")
          assert_equal "#{Rails.env}-auth-app-ps256-a", kid
        end

        test "installing twice in one process accepts the values the installer exported" do
          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)
          kid = ENV.fetch("JWT_AUTH_ORG_ACTIVE_KID")

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal kid, ENV.fetch("JWT_AUTH_ORG_ACTIVE_KID")
        end

        test "explicit local jwt env values are not replaced" do
          ENV["AUTH_JWT_ACTIVE_KID"] = "explicit-auth-kid"
          ENV["AUTH_JWT_PRIVATE_KEYSET"] = '{"explicit-auth-kid":"private"}'
          ENV["AUTH_JWT_PUBLIC_KEYSET"] = '{"keys":[]}'

          JitSecurityJwtLocalKeysetInstaller.install!(store_path: @store_path)

          assert_equal "explicit-auth-kid", ENV["AUTH_JWT_ACTIVE_KID"]
          assert_equal '{"explicit-auth-kid":"private"}', ENV["AUTH_JWT_PRIVATE_KEYSET"]
          assert_equal '{"keys":[]}', ENV["AUTH_JWT_PUBLIC_KEYSET"]
        end

        private

        def clear_local_jwt_env!
          @env_keys.each { |key| ENV.delete(key) }
        end

        def local_jwt_env_keys
          keys = %w(AUTH_JWT_ACTIVE_KID AUTH_JWT_PRIVATE_KEYSET AUTH_JWT_PUBLIC_KEYSET)
          JitSecurityJwtRegistry::SURFACE_NAMESPACES.each do |namespace|
            keys << "JWT_#{namespace}_ACTIVE_KID"
            keys << "JWT_#{namespace}_PRIVATE_KEY"
            keys << "JWT_#{namespace}_PUBLIC_KEYSET"
          end
          JitSecurityJwtRegistry::OIDC_CLIENT_NAMESPACES.each do |namespace|
            keys << "OIDC_CLIENT_#{namespace}_ACTIVE_KID"
            keys << "OIDC_CLIENT_#{namespace}_PRIVATE_KEY"
            keys << "OIDC_CLIENT_#{namespace}_PUBLIC_KEYSET"
          end
          keys
        end
      end
    end
  end
end
