# frozen_string_literal: true

require "test_helper"

class ClientAuthApiResponseVerifierTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  class JwksClient
    def initialize(key)
      @key = key
    end

    public

    def public_key_for(kid:)
      raise ArgumentError unless kid == "governance-app"

      @key
    end
  end

  def setup
    @key = OpenSSL::PKey::RSA.generate(3_072)
    @request_id = SecureRandom.uuid
    @now = Time.current.change(usec: 0)
  end

  test "accepts a valid response only for the exact request and credential lookup result" do
    token = signed_response(
      operation: "credential_lookup",
      result: "credential",
      attributes: { "sub" => "a" * 21, "credential_record" => "signed-record", "sign_count" => 2 },
    )

    result = verify(token)

    assert_predicate result, :verified?
    assert_equal "credential", result.claims.fetch("result")
    assert_equal "a" * 21, result.claims.fetch("sub")
    assert_equal 2, result.claims.fetch("sign_count")
  end

  test "verifies App identity lookup responses with the approved claim sets" do
    operation = "passkey_identity_lookup"
    resolved = signed_response(operation:, result: "resolved", attributes: { "sub" => "a" * 21 })
    missing = signed_response(operation:, result: "not_active", attributes: {})
    invalid = signed_response(operation:, result: "resolved", attributes: { "sub" => "0" })

    assert_predicate verify(resolved, operation:), :verified?
    assert_predicate verify(missing, operation:), :verified?
    assert_equal :invalid, verify(invalid, operation:).status
  end

  test "rejects an otherwise valid response bound to a different request id" do
    token = signed_response(
      operation: "credential_lookup",
      result: "not_active",
      attributes: {},
    )

    result = ClientAuthApiResponseVerifier.new(
      token:, operation: "credential_lookup", request_id: SecureRandom.uuid,
      jwks_client: JwksClient.new(@key), now: @now,
    ).call

    assert_equal :invalid, result.status
  end

  test "rejects extra attributes and unsupported result combinations" do
    extra_claim = signed_response(
      operation: "credential_lookup",
      result: "not_active",
      attributes: { "sub" => "a" * 21 },
    )
    unsupported_result = signed_response(
      operation: "credential_lookup",
      result: "verified",
      attributes: {},
    )

    assert_equal :invalid, verify(extra_claim).status
    assert_equal :invalid, verify(unsupported_result).status
  end

  test "a social link result requires the exact tab version and a short opaque reference" do
    operation = "settings_social_link_candidate"
    attributes = { "flow" => { "id" => "a" * 21, "version" => 2 }, "result_ref" => "b" * 43 }
    valid = signed_response(operation:, result: "candidate_received", attributes:)
    wrong_version = signed_response(
      operation:, result: "candidate_received", attributes: attributes.merge(
        "flow" => { "id" => "a" * 21,
                    "version" => 1, },
      ),
    )

    assert_predicate verify(valid, operation:), :verified?
    assert_equal :invalid, verify(wrong_version, operation:).status
  end

  test "requires a nonnegative authentication epoch in a verified credential commit" do
    valid = signed_response(
      operation: "credential_commit", result: "verified",
      attributes: { "sub" => "a" * 21, "authentication_epoch" => 7 },
    )
    missing = signed_response(
      operation: "credential_commit", result: "verified", attributes: { "sub" => "a" * 21 },
    )
    negative = signed_response(
      operation: "credential_commit", result: "verified",
      attributes: { "sub" => "a" * 21, "authentication_epoch" => -1 },
    )

    assert_predicate verify(valid, operation: "credential_commit"), :verified?
    assert_equal :invalid, verify(missing, operation: "credential_commit").status
    assert_equal :invalid, verify(negative, operation: "credential_commit").status
  end

  test "telephone registration completion requires an explicit nonnegative authentication epoch" do
    operation = "registration_credential"
    attributes = { "sub" => "a" * 21, "registration_id" => "a" * 21 }
    [0, 1].each do |epoch|
      token = signed_response(
        operation:, result: "completed", attributes: attributes.merge("authentication_epoch" => epoch),
      )

      assert_predicate verify(token, operation:), :verified?
    end

    [{}, { "authentication_epoch" => -1 }, { "authentication_epoch" => "0" }].each do |epoch|
      token = signed_response(operation:, result: "completed", attributes: attributes.merge(epoch))

      assert_equal :invalid, verify(token, operation:).status
    end
  end

  test "requires an explicit unique list of known methods in signed App step-up account status" do
    operation = "step_up_account_status"
    attributes = { "sub" => "a" * 21, "authentication_epoch" => 0, "security_mode_id" => SecurityModeConfigurable::NORMAL }
    [[], %w(passkey), %w(passkey totp email_otp)].each do |methods|
      token = signed_response(
        operation:, result: "verified", attributes: attributes.merge("available_methods" => methods),
      )

      assert_predicate verify(token, operation:), :verified?
    end
    [nil, "passkey", %w(passkey passkey), %w(secret)].each do |methods|
      token = signed_response(
        operation:, result: "verified", attributes: attributes.merge("available_methods" => methods),
      )

      assert_equal :invalid, verify(token, operation:).status
    end
    missing = signed_response(operation:, result: "verified", attributes:)

    assert_equal :invalid, verify(missing, operation:).status
  end

  test "rejects a credential response with a missing or negative sign count" do
    missing = signed_response(
      operation: "credential_lookup", result: "credential",
      attributes: { "sub" => "a" * 21, "credential_record" => "signed-record" },
    )
    negative = signed_response(
      operation: "credential_lookup", result: "credential",
      attributes: { "sub" => "a" * 21, "credential_record" => "signed-record", "sign_count" => -1 },
    )

    assert_equal :invalid, verify(missing).status
    assert_equal :invalid, verify(negative).status
  end

  test "rejects expired, wrong-issuer and wrong-algorithm responses" do
    expired = signed_response(
      operation: "credential_lookup", result: "not_active", attributes: {}, exp: @now.to_i,
    )
    wrong_issuer = signed_response(
      operation: "credential_lookup", result: "not_active", attributes: {}, iss: "https://attacker.invalid",
    )
    wrong_algorithm = signed_response(
      operation: "credential_lookup", result: "not_active", attributes: {}, algorithm: "RS256",
    )

    assert_equal :invalid, verify(expired).status
    assert_equal :invalid, verify(wrong_issuer).status
    assert_equal :invalid, verify(wrong_algorithm).status
  end

  test "accepts an Org response only in the Org realm" do
    token = signed_response(
      operation: "credential_lookup", result: "not_active", attributes: {},
      audience: JumpRtSurface.issuer_origin("AUTH_ORG"),
    )

    assert_predicate verify(token, realm: :org), :verified?
    assert_equal :invalid, verify(token).status
  end

  private

  def verify(token, operation: "credential_lookup", realm: :app)
    ClientAuthApiResponseVerifier.new(
      token:, operation:, request_id: @request_id, realm:,
      jwks_client: JwksClient.new(@key), now: @now,
    ).call
  end

  def signed_response(operation:, result:, attributes:, iss: JumpRtSurface.return_origin("BASE_APP"),
                      audience: JumpRtSurface.issuer_origin("AUTH_APP"),
                      exp: @now.to_i + 60, algorithm: "PS256")
    payload = {
      "iss" => iss,
      "aud" => audience,
      "iat" => @now.to_i,
      "exp" => exp,
      "jti" => SecureRandom.uuid,
      "request_id" => @request_id,
      "operation" => operation,
      "result" => result,
    }.merge(attributes)
    JWT.encode(
      payload,
      @key,
      algorithm,
      { "kid" => "governance-app", "typ" => "base-auth-api-response+jwt" },
    )
  end
end
