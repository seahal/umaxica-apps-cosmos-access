# frozen_string_literal: true

require "test_helper"
require "support/webauthn_fake_client_helper"

class ClientAuthCredentialRecordJwtTest < ActiveSupport::TestCase
  include WebauthnFakeClientHelper

  self.fixture_table_names = []

  test "issues a signed credential record with the assertion verifier inputs" do
    credential = fake_credential_record_attrs(webauthn_fake_client)
    public_key = credential.fetch(:public_key)
    token = ClientAuthCredentialRecordJwt.issue(
      sub: "a" * 21,
      credential_id: credential.fetch(:webauthn_id),
      public_key:,
      user_handle: Base64.urlsafe_encode64("user-handle", padding: false),
      backup_eligible: true,
      sign_count: 3,
      now: Time.zone.parse("2026-11-18T12:00:00Z"),
    )

    result = ClientAuthCredentialRecordVerifier.new(
      token:, now: Time.zone.parse("2026-11-18T12:00:10Z"),
    ).call

    assert_predicate result, :verified?
    assert_equal 3, result.claims.fetch("sign_count")
    assert_equal public_key, result.claims.fetch("public_key")
  end

  test "binds an Org credential record to the Org issuer and audience" do
    token = ClientAuthCredentialRecordJwt.issue(
      realm: :org, sub: "2" * 16, credential_id: "Y3JlZGVudGlhbA", public_key: "COSE public key bytes",
      user_handle: "dXNlci1oYW5kbGU", backup_eligible: false, sign_count: 0,
    )

    result = ClientAuthCredentialRecordVerifier.new(token:, realm: :org).call

    assert_predicate result, :verified?
    assert_equal JumpRtSurface.return_origin("BASE_ORG"), result.claims.fetch("aud")
    assert_equal "issuer", ClientAuthCredentialRecordVerifier.new(token:).call.reason
  end

  test "refuses malformed credential facts before signing" do
    assert_raises(ArgumentError) do
      ClientAuthCredentialRecordJwt.issue(
        sub: "a" * 21,
        credential_id: "credential",
        public_key: "public-key",
        user_handle: "user-handle",
        backup_eligible: true,
        sign_count: -1,
      )
    end
  end
end
