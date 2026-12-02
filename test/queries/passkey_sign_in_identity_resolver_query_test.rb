# frozen_string_literal: true

require "test_helper"

class PasskeySignInIdentityResolverQueryTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "resolves a normalized email to the identity returned by Base" do
    identifier = " User@example.com "
    subject_ref = "a" * 21
    api = Minitest::Mock.new
    api.expect(
      :call,
      ClientAuthApiClient::Result.new(
        status: :verified, claims: { "result" => "resolved", "sub" => subject_ref }, reason: nil,
      ),
      [],
      operation: "passkey_identity_lookup",
      attributes: { identifier: IdentifierBlindIndex.normalize_email(identifier) },
    )

    identity = PasskeySignInIdentityResolverQuery.new(api_client: api).call(identifier:, identifier_type: :email)

    assert_equal subject_ref, identity.subject_ref
    api.verify
  end

  test "resolves a formatted telephone using the existing E.164 normalization" do
    identifier = "090-1234-5678"
    subject_ref = "b" * 21
    api = Minitest::Mock.new
    api.expect(
      :call,
      ClientAuthApiClient::Result.new(
        status: :verified, claims: { "result" => "resolved", "sub" => subject_ref }, reason: nil,
      ),
      [],
      operation: "passkey_identity_lookup",
      attributes: { identifier: IdentifierBlindIndex.normalize_telephone(identifier) },
    )

    identity = PasskeySignInIdentityResolverQuery.new(api_client: api).call(identifier:, identifier_type: :telephone)

    assert_equal subject_ref, identity.subject_ref
    api.verify
  end

  test "returns nil for an identifier that matches neither normalization rule" do
    api = Minitest::Mock.new

    identity = PasskeySignInIdentityResolverQuery.new(api_client: api).call(
      identifier_type: :email,
      identifier: "not an identifier",
    )

    assert_nil identity
    api.verify
  end

  test "returns nil when Base reports that the identity is not eligible" do
    identifier = "unknown@example.com"
    api = Minitest::Mock.new
    api.expect(
      :call,
      ClientAuthApiClient::Result.new(status: :verified, claims: { "result" => "not_active" }, reason: nil),
      [],
      operation: "passkey_identity_lookup",
      attributes: { identifier: IdentifierBlindIndex.normalize_email(identifier) },
    )

    identity = PasskeySignInIdentityResolverQuery.new(api_client: api).call(identifier:, identifier_type: :email)

    assert_nil identity
    api.verify
  end

  test "does not resolve a telephone submitted as email" do
    api = Minitest::Mock.new

    assert_nil PasskeySignInIdentityResolverQuery.new(api_client: api).call(
      identifier: "090-1234-5678", identifier_type: :email,
    )
    api.verify
  end

  test "does not resolve an email submitted as telephone" do
    api = Minitest::Mock.new

    assert_nil PasskeySignInIdentityResolverQuery.new(api_client: api).call(
      identifier: "user@example.com", identifier_type: :telephone,
    )
    api.verify
  end

  test "returns nil for a non-string identifier value" do
    api = Minitest::Mock.new

    identity = PasskeySignInIdentityResolverQuery.new(api_client: api).call(
      identifier_type: :email,
      identifier: ["user@example.com"],
    )

    assert_nil identity
    api.verify
  end
end
