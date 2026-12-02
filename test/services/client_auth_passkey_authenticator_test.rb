# typed: false
# frozen_string_literal: true

require "test_helper"
require "support/webauthn_fake_client_helper"

class ClientAuthPasskeyAuthenticatorTest < ActiveSupport::TestCase
  include WebauthnFakeClientHelper

  self.fixture_table_names = []

  ORIGIN = "https://auth.umaxica.app"
  SUBJECT = "a" * 21

  class ApiClient
    attr_reader :operations

    def initialize(commit_result: :verified, credential_record: "signed-record", lookup_subject: SUBJECT,
                   step_up_epochs: [4, 4])
      @commit_result = commit_result
      @credential_record = credential_record
      @lookup_subject = lookup_subject
      @step_up_epochs = step_up_epochs.dup
      @operations = []
    end

    def call(operation:, attributes:)
      operations << [operation, attributes]
      case operation
      when "passkey_identity_lookup"
        ClientAuthApiClient::Result.new(
          status: :verified, claims: { "result" => "resolved", "sub" => SUBJECT }, reason: nil,
        )
      when "credential_lookup"
        ClientAuthApiClient::Result.new(
          status: :verified,
          claims: {
            "result" => "credential",
            "credential_record" => @credential_record,
            "sign_count" => 0,
            "sub" => @lookup_subject,
          },
          reason: nil,
        )
      when "step_up_account_status"
        ClientAuthApiClient::Result.new(
          status: :verified,
          claims: {
            "result" => "verified",
            "sub" => SUBJECT,
            "security_mode_id" => SecurityModeConfigurable::NORMAL,
            "authentication_epoch" => @step_up_epochs.shift,
          },
          reason: nil,
        )
      when "credential_commit"
        ClientAuthApiClient::Result.new(
          status: :verified,
          claims: { "result" => @commit_result.to_s, "sub" => SUBJECT, "authentication_epoch" => 4 },
          reason: nil,
        )
      end
    end
  end

  setup do
    @client = webauthn_fake_client(origin: ORIGIN)
    @record = fake_credential_record_attrs(@client)
    @challenge = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    @assertion = fake_assertion(
      @client, challenge: @challenge, user_verified: true, sign_count: 1, user_handle: "user-handle",
    ).slice("id", "rawId", "response", "type")
    @credential_id = @assertion.fetch("rawId")
    @record_claims = {
      "sub" => SUBJECT,
      "credential_id" => @credential_id,
      "public_key" => @record.fetch(:public_key),
      "user_handle" => Base64.urlsafe_encode64("user-handle", padding: false),
      "backup_eligible" => false,
      "sign_count" => 0,
    }
    @config = Webauthn::RelyingPartyConfig.new(rp_id: "auth.umaxica.app", origin: ORIGIN)
    @now = Time.current.change(usec: 0)
  end

  {
    email: [" User@example.com ", "user@example.com"],
    telephone: ["090-1234-5678", "+819012345678"],
  }.each do |identifier_type, (identifier, normalized)|
    test "verifies and commits the signed H3 credential after #{identifier_type} selects its Identity" do
      signing_key = OpenSSL::PKey::RSA.generate(3072)
      api = nil
      result =
        BaseAppH3DevelopmentKeys.stub(:record_private_key, signing_key) do
          record = BaseAppH3CredentialRecord.issue(
            subject: SUBJECT,
            credential_id: @credential_id,
            public_key: @record_claims.fetch("public_key"),
            user_handle: @record_claims.fetch("user_handle"),
            backup_eligible: false,
            sign_count: 0,
            now: @now,
          )
          api = ApiClient.new(credential_record: record)
          identity = PasskeySignInIdentityResolverQuery.new(api_client: api).call(identifier:, identifier_type:)
          with_dependencies(api, nil) do
            ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).call(
              credential_params: @assertion, challenge: @challenge, expected_subject: identity.subject_ref,
            )
          end
        end

      assert_predicate result, :success?
      assert_equal SUBJECT, result.subject_ref
      assert_equal 4, result.authentication_epoch
      assert_equal 3, api.operations.length
      assert_equal ["passkey_identity_lookup", { identifier: normalized }], api.operations.first
      assert_equal "credential_lookup", api.operations[1].first
      assert_equal "credential_commit", api.operations.last.first
      assert api.operations.last.last.fetch(:user_verified)
      assert api.operations.last.last.fetch(:user_present)
      assert_equal 1, api.operations.last.last.fetch(:sign_count)
    end
  end

  test "rejects malformed assertion before calling Governance" do
    api = ApiClient.new
    invalid = @assertion.merge("extra" => "value")

    result =
      with_dependencies(api, nil) do
        ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).call(
          credential_params: invalid, challenge: @challenge,
        )
      end

    assert_equal :invalid, result.status
    assert_empty api.operations
  end

  test "refuses when Governance no longer accepts the verified credential" do
    api = ApiClient.new(commit_result: :not_active)
    record_verifier = Object.new
    claims = @record_claims
    record_verifier.define_singleton_method(:call) do
      ClientAuthCredentialRecordVerifier::Result.new(status: :verified, claims:, reason: nil)
    end

    result =
      with_dependencies(api, record_verifier) do
        ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).call(
          credential_params: @assertion, challenge: @challenge,
        )
      end

    assert_equal :invalid, result.status
    assert_equal "credential_commit", result.reason
  end

  test "direct sign-in cannot commit a passkey belonging to a different subject" do
    api = ApiClient.new
    verification = ClientAuthCredentialRecordVerifier::Result.new(
      status: :verified, claims: @record_claims, reason: nil,
    )

    result =
      with_dependencies(api, -> { verification }) do
        ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).call(
          credential_params: @assertion, challenge: @challenge, expected_subject: "b" * 21,
        )
      end

    assert_equal :invalid, result.status
    assert_equal "credential_binding", result.reason
    assert_equal ["credential_lookup"], api.operations.map(&:first)
  end

  test "step-up cannot commit a passkey belonging to a different subject" do
    api = ApiClient.new
    verification = ClientAuthCredentialRecordVerifier::Result.new(
      status: :verified, claims: @record_claims, reason: nil,
    )

    result =
      with_dependencies(api, -> { verification }) do
        ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).step_up(
          credential_params: @assertion, challenge: @challenge, expected_subject: "b" * 21,
        )
      end

    assert_equal :invalid, result.status
    assert_equal "credential_binding", result.reason
    assert_equal ["credential_lookup"], api.operations.map(&:first)
  end

  test "step-up refuses when the account epoch changes after the assertion commit" do
    api = ApiClient.new(step_up_epochs: [4, 5])
    verification = ClientAuthCredentialRecordVerifier::Result.new(
      status: :verified, claims: @record_claims, reason: nil,
    )
    result =
      with_dependencies(api, -> { verification }) do
        ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).step_up(
          credential_params: @assertion, challenge: @challenge, expected_subject: SUBJECT,
        )
      end

    assert_equal :invalid, result.status
    assert_equal "step_up_account_changed", result.reason
    assert_equal %w(credential_lookup step_up_account_status credential_commit step_up_account_status),
                 api.operations.map(&:first)
  end

  test "refuses a signed credential whose subject differs from the signed lookup response" do
    api = ApiClient.new(lookup_subject: "b" * 21)
    verification = ClientAuthCredentialRecordVerifier::Result.new(
      status: :verified, claims: @record_claims, reason: nil,
    )

    result = authenticate_with_record_result(api, verification)

    assert_equal :invalid, result.status
    assert_equal "credential_binding", result.reason
    assert_equal ["credential_lookup"], api.operations.map(&:first)
  end

  test "refuses without attempting a commit when the credential verification key is unavailable" do
    api = ApiClient.new
    verification = ClientAuthCredentialRecordVerifier::Result.new(
      status: :unavailable, claims: nil, reason: "credential_record_key",
    )

    result = authenticate_with_record_result(api, verification)

    assert_predicate result, :unavailable?
    assert_equal ["credential_lookup"], api.operations.map(&:first)
  end

  private

  def authenticate_with_record_result(api, verification)
    with_dependencies(api, -> { verification }) do
      ClientAuthPasskeyAuthenticator.new(api_client: api, now: -> { @now }).call(
        credential_params: @assertion, challenge: @challenge,
      )
    end
  end

  def with_dependencies(_api, record_verifier)
    Webauthn::RelyingPartyConfigResolver.stub(:resolve, @config) do
      if record_verifier
        ClientAuthCredentialRecordVerifier.stub(:new, ->(**_args) { record_verifier }) { yield }
      else
        yield
      end
    end

  end
end
