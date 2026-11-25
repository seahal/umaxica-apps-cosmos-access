# frozen_string_literal: true

require "test_helper"
require "support/webauthn_fake_client_helper"

module Webauthn
  class BrowserContextAndUvPolicyTest < ActiveSupport::TestCase
    include WebauthnFakeClientHelper

    class ExplicitSameOriginClient < WebAuthn::FakeClient
      private

      def data_json_for(...)
        JSON.parse(super).merge("crossOrigin" => false).to_json
      end
    end

    %w(auth.umaxica.app auth.umaxica.org).each do |rp_id|
      test "assertions from #{rp_id} require a top-level same-origin ceremony" do
        origin = "https://#{rp_id}"
        config = RelyingPartyConfig.new(rp_id:, origin:)
        authenticator = WebAuthn::FakeAuthenticator.new
        original = webauthn_fake_client(origin:, authenticator:)
        explicit = ExplicitSameOriginClient.new(origin, encoding: :base64url, authenticator:)
        record = fake_credential_record_attrs(original)
        [original, explicit].each do |client|
          context = verify_assertion(client, config, record)

          assert_predicate context, :aal2_aligned?
        end

        [
          { cross_origin: true },
          { cross_origin: true, top_origin: "https://other.example.test" },
          { top_origin: "https://other.example.test" },
        ].each do |fields|
          client = WebAuthn::FakeClient.new(origin, encoding: :base64url, authenticator:, **fields)

          assert_raises(WebAuthn::TopOriginVerificationError) { verify_assertion(client, config, record) }
        end
      end
    end

    test "UV purposes cannot be supplied by arbitrary policy instances" do
      UvPolicy::REGISTRY.each_value do |registered|
        assert_same registered, UvPolicy.for(registered)
        assert_same registered, UvPolicy.for(registered.purpose)
        assert_same registered, UvPolicy.for(registered.purpose.to_s)
      end
      unregistered = UvPolicy.new(:direct_sign_in, client_value: "discouraged")

      assert_raises(UvPolicy::UnknownPurposeError) { UvPolicy.for(unregistered) }
      assert_raises(UvPolicy::UnknownPurposeError) { UvPolicy.for(:unknown) }
      assert_raises(UvPolicy::UnknownPurposeError) { UvPolicy.for(nil) }
    end

    test "App reports a cross-origin assertion as a credential refusal without committing it" do
      config = RelyingPartyConfigResolver.resolve(Surface.for(:app))
      client = WebAuthn::FakeClient.new(config.origin, encoding: :base64url, cross_origin: true)
      record = fake_credential_record_attrs(client)
      challenge = SecureRandom.urlsafe_base64(32)
      user_handle = SecureRandom.random_bytes(32)
      assertion = fake_assertion(client, challenge:, user_handle:).slice("id", "rawId", "response", "type")
      service = ClientAuthPasskeyAuthenticator.new
      lookup = ClientAuthPasskeyAuthenticator::Lookup.new(
        status: :success, reason: nil,
        claims: {
          "sign_count" => record.fetch(:sign_count),
          "credential_record_claims" => {
            "public_key" => record.fetch(:public_key),
            "user_handle" => Base64.urlsafe_encode64(user_handle, padding: false),
            "backup_eligible" => false,
          },
        },
      )

      service.stub(:lookup_credential, lookup) do
        service.stub(:commit_assertion, ->(**) { flunk("cross-origin assertion reached credential commit") }) do
          result = service.call(credential_params: assertion, challenge:)

          assert_equal :invalid, result.status
          assert_equal "assertion_rejected", result.reason
        end
      end
    end

    private

    def verify_assertion(client, config, record)
      challenge = SecureRandom.urlsafe_base64(32)
      AssertionVerifier.verify!(
        credential_params: fake_assertion(client, challenge:), challenge:, config:,
        public_key: record.fetch(:public_key), sign_count: record.fetch(:sign_count), purpose: :direct_sign_in,
      )
    end
  end
end
