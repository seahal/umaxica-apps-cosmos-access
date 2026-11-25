# typed: false
# frozen_string_literal: true

# Verifies a discoverable passkey assertion against Governance's live credential authority.
class ClientAuthPasskeyAuthenticator
  Result =
    Data.define(
      :status, :subject_ref, :authentication_event_at, :authentication_epoch, :reason,
    ) do
      def success? = status == :success

      def unavailable? = status == :unavailable
    end

  Lookup =
    Data.define(:status, :claims, :reason) do
      def success? = status == :success

      def unavailable? = status == :unavailable
    end

  MAX_ASSERTION_BYTES = 24_576
  BASE64URL_PATTERN = /\A[A-Za-z0-9_-]+\z/

  def initialize(realm: :app, api_client: ClientAuthApiClient.new(realm:), now: -> { Time.current })
    @realm = realm
    @api_client = api_client
    @now = now
  end

  public

  def call(credential_params:, challenge:, expected_subject: nil)
    authenticate(credential_params:, challenge:, purpose: :direct_sign_in, expected_subject:)
  end

  def step_up(credential_params:, challenge:, expected_subject:)
    return invalid("credential_binding") unless expected_subject.is_a?(String) && expected_subject.present?

    authenticate(credential_params:, challenge:, purpose: :ordinary_step_up, expected_subject:)
  end

  private

  def authenticate(credential_params:, challenge:, purpose:, expected_subject:)
    return invalid("assertion_shape") unless valid_assertion?(credential_params)

    credential_id = credential_params.fetch("rawId")
    lookup = lookup_credential(credential_id)
    unless lookup.success?
      return Result.new(
        status: lookup.status, subject_ref: nil, authentication_event_at: nil, authentication_epoch: nil,
        reason: lookup.reason,
      )
    end

    return invalid("credential_binding") if expected_subject && lookup.claims.fetch("sub") != expected_subject

    if purpose == :ordinary_step_up
      eligibility = step_up_eligibility(expected_subject)
      return eligibility if eligibility.is_a?(Result)
    end

    authentication = verify_assertion(credential_params:, challenge:, lookup: lookup.claims, purpose:)
    return authentication unless authentication.is_a?(Webauthn::AuthenticationContext)

    committed = commit_assertion(credential_id:, lookup: lookup.claims, authentication:)
    return committed unless committed.success?

    if purpose == :ordinary_step_up
      current = step_up_eligibility(expected_subject)
      return current if current.is_a?(Result)
      if @realm == :app && current.fetch("authentication_epoch") != committed.authentication_epoch
        return invalid("step_up_account_changed")
      end
    end

    Result.new(
      status: :success,
      subject_ref: lookup.claims.fetch("sub"),
      authentication_event_at: now.call,
      authentication_epoch: committed.authentication_epoch,
      reason: nil,
    )
  rescue KeyError, ArgumentError, TypeError, Webauthn::AssertionVerifier::VerificationError,
         Webauthn::RelyingPartyConfig::InvalidConfigError, WebAuthn::Error
    invalid("assertion_rejected")
  end

  attr_reader :api_client, :now

  def step_up_eligibility(subject)
    proof = api_client.call(operation: "step_up_account_status", attributes: { sub: subject })
    return unavailable(proof.reason) if proof.unavailable?
    return invalid("step_up_account_status") unless proof.verified? && proof.claims["result"] == "verified" &&
      proof.claims["sub"] == subject

    methods = BaseStepUpMethodPolicy.for(realm: @realm.to_s, security_mode_id: proof.claims["security_mode_id"])
    return invalid("step_up_method_not_allowed") unless methods.key?(:passkey)

    proof.claims
  end

  def lookup_credential(credential_id)
    result = api_client.call(operation: "credential_lookup", attributes: { credential_id: })
    return Lookup.new(status: :unavailable, claims: nil, reason: result.reason) if result.unavailable?
    return Lookup.new(status: :invalid, claims: nil, reason: "credential_lookup") unless
      result.verified? && result.claims.fetch("result") == "credential"

    record = ClientAuthCredentialRecordVerifier.new(
      token: result.claims.fetch("credential_record"), realm: @realm, now: now.call,
    ).call
    return Lookup.new(status: :unavailable, claims: nil, reason: "credential_record_key") if record.unavailable?
    return Lookup.new(status: :invalid, claims: nil, reason: "credential_record") unless record.verified?
    return Lookup.new(status: :invalid, claims: nil, reason: "credential_binding") unless
      record.claims.fetch("credential_id") == credential_id && record.claims.fetch("sub") == result.claims.fetch("sub")

    Lookup.new(
      status: :success,
      claims: {
        "sub" => record.claims.fetch("sub"),
        "credential_record_claims" => record.claims,
        "sign_count" => result.claims.fetch("sign_count"),
      }.freeze,
      reason: nil,
    )
  end

  def verify_assertion(credential_params:, challenge:, lookup:, purpose:)
    record = lookup.fetch("credential_record_claims")
    config = Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(@realm))
    authentication = Webauthn::AssertionVerifier.verify!(
      credential_params:,
      challenge:,
      config:,
      public_key: record.fetch("public_key"),
      sign_count: lookup.fetch("sign_count"),
      purpose:,
      expected_user_handle: Base64.urlsafe_decode64(record.fetch("user_handle")),
      backup_eligible: record.fetch("backup_eligible"),
    )
    return invalid("assurance") unless authentication.aal2_aligned?
    return invalid("credential_id") unless authentication.webauthn_id == record.fetch("credential_id")

    authentication
  end

  def commit_assertion(credential_id:, lookup:, authentication:)
    auth_time = now.call.to_i
    result = api_client.call(
      operation: "credential_commit",
      attributes: {
        credential_id:,
        sub: lookup.fetch("sub"),
        auth_time:,
        user_verified: authentication.user_verified,
        user_present: authentication.user_present,
        sign_count: authentication.sign_count,
      },
    )
    return unavailable(result.reason) if result.unavailable?
    return invalid("credential_commit") unless result.verified? && result.claims.fetch("result") == "verified" &&
      result.claims.fetch("sub") == lookup.fetch("sub") &&
      result.claims.fetch("authentication_epoch").is_a?(Integer) && result.claims.fetch("authentication_epoch") >= 0

    Result.new(
      status: :success, subject_ref: lookup.fetch("sub"), authentication_event_at: now.call,
      authentication_epoch: result.claims.fetch("authentication_epoch"), reason: nil,
    )
  end

  def valid_assertion?(value)
    return false unless value.is_a?(Hash) && value.keys.sort == %w(id rawId response type)
    return false unless value["type"] == "public-key" && value["id"].is_a?(String) &&
      value["rawId"].is_a?(String) && value["id"] == value["rawId"] && BASE64URL_PATTERN.match?(value["rawId"])

    response = value["response"]
    return false unless response.is_a?(Hash) &&
      response.keys.sort == %w(authenticatorData clientDataJSON signature userHandle)

    response.values.all? do |encoded|
      encoded.nil? || (
        encoded.is_a?(String) && BASE64URL_PATTERN.match?(encoded) && encoded.bytesize <= MAX_ASSERTION_BYTES
      )
    end && value.to_json.bytesize <= MAX_ASSERTION_BYTES
  end

  def invalid(reason)
    Result.new(status: :invalid, subject_ref: nil, authentication_event_at: nil, authentication_epoch: nil, reason:)
  end

  def unavailable(reason)
    Result.new(
      status: :unavailable, subject_ref: nil, authentication_event_at: nil, authentication_epoch: nil, reason:,
    )
  end
end
