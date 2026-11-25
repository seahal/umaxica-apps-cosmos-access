# frozen_string_literal: true

require "test_helper"
require "support/webauthn_fake_client_helper"

class ClientAuthTelephonePasskeyRecordTest < ActiveSupport::TestCase
  include WebauthnFakeClientHelper

  test "a signed telephone record yields the encoded key accepted by assertion verification" do
    origin = "https://auth.umaxica.app"
    client = webauthn_fake_client(origin:)
    key = fake_credential_record_attrs(client).fetch(:public_key)
    challenge = SecureRandom.urlsafe_base64(32)
    assertion = fake_assertion(client, challenge:, user_verified: true, sign_count: 1, user_handle: "user-handle")
    record = ClientAuthCredentialRecordJwt.issue(
      sub: PublicId.generate, credential_id: assertion.fetch("rawId"), public_key: key,
      user_handle: Base64.urlsafe_encode64("user-handle", padding: false), backup_eligible: false, sign_count: 0,
    )
    verified = ClientAuthCredentialRecordVerifier.new(token: record).call

    assert_predicate verified, :verified?
    assert_equal key, verified.claims.fetch("public_key")
    config = Webauthn::RelyingPartyConfig.new(rp_id: "auth.umaxica.app", origin:)
    result = Webauthn::AssertionVerifier.verify!(
      credential_params: assertion, challenge:, config:,
      public_key: verified.claims.fetch("public_key"), sign_count: 0, purpose: :direct_sign_in,
    )

    assert_predicate result, :aal2_aligned?
  end
end
