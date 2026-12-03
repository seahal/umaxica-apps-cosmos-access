# typed: false
# frozen_string_literal: true

require "jwt"

# Verifies Governance's signed reply to one exact Access request.
class ClientAuthApiResponseVerifier
  Result =
    Data.define(:status, :claims, :reason) do
      def verified? = status == :verified

      def unavailable? = status == :unavailable
    end

  TOKEN_TYPE = "base-auth-api-response+jwt"
  ALGORITHM = JitSecurityJwtJwk::ALGORITHM
  MAX_TOKEN_BYTES = 32_768
  MAX_SIGN_COUNT = 4_294_967_295
  FORBIDDEN_HEADERS = %w(crit jku jwk x5u x5c zip).freeze
  UUID_V4_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i
  BASE64URL_PATTERN = /\A[A-Za-z0-9_-]+\z/
  BASE_CLAIMS = %w(iss aud iat exp jti request_id operation result).freeze
  RESULT_CLAIMS = {
    "credential_lookup" => {
      "credential" => %w(sub credential_record sign_count),
      "not_active" => [],
      "replay" => [],
    },
    "credential_commit" => {
      "verified" => %w(authentication_epoch sub),
      "not_active" => [],
      "replay" => [],
    },
    "passkey_identity_lookup" => { "resolved" => %w(sub), "not_active" => [] },
    "email_authentication_lookup" => { "deliverable" => %w(contact_ref), "not_active" => [] },
    "step_up_email_choices" => { "available" => %w(choices sub), "not_active" => [] },
    "step_up_email_deliver" => { "delivered" => [], "not_active" => [] },
    "step_up_totp_choices" => { "available" => %w(choices sub), "not_active" => [] },
    "step_up_totp_verify" => { "verified" => %w(authentication_epoch credential_ref sub), "not_active" => [] },
    "step_up_account_status" => {
      "verified" => %w(authentication_epoch available_methods security_mode_id sub),
      "not_active" => [],
    },
    "admission_account_status" => { "verified" => %w(authentication_epoch sub), "not_active" => [] },
    "secret_authentication" => { "verified" => %w(authentication_epoch sub), "not_active" => [] },
    "email_authentication_commit" => { "verified" => %w(authentication_epoch sub), "not_active" => [] },
    "social_authentication" => { "verified" => %w(authentication_epoch sub), "not_active" => [] },
    "settings_social_link_admission" => { "admitted" => %w(sub provider expires_at flow) },
    "settings_social_link_candidate" => {
      "candidate_received" => %w(flow result_ref),
      "cancelled" => %w(flow),
      "refused" => %w(flow),
    },
    "first_method_admission" => { "admitted" => %w(sub deadline) },
    "first_email_candidate" => { "candidate_received" => %w(result_ref) },
    "first_totp_candidate" => { "candidate_received" => %w(result_ref) },
    "settings_totp_admission" => { "admitted" => %w(sub deadline) },
    "settings_email_admission" => { "admitted" => %w(sub deadline) },
    "settings_email_candidate" => { "candidate_received" => %w(result_ref) },
    "settings_telephone_admission" => { "admitted" => %w(sub deadline) },
    "settings_telephone_candidate" => { "candidate_received" => %w(result_ref) },
    "settings_totp_candidate" => { "candidate_received" => %w(result_ref) },
    "settings_passkey_admission" => { "admitted" => %w(sub user_handle excluded_credentials deadline) },
    "settings_passkey_candidate" => { "candidate_received" => %w(result_ref) },
    "registration_start" => {
      "started" => %w(sub registration_id user_handle deadline),
      "completed" => %w(sub registration_id),
      "sign_in_instead" => [],
      "ineligible" => [],
      "conflict" => [],
      "not_active" => [],
      "replay" => [],
      "unavailable" => [],
    },
    "registration_cancellation" => %w(cancelled completed conflict not_active replay).index_with { [] }.freeze,
    "registration_credential" => {
      "completed" => %w(authentication_epoch sub registration_id),
      "sign_in_instead" => [],
      "credential_rejected" => [],
      "conflict" => [],
      "not_active" => [],
      "replay" => [],
    },
  }.freeze

  def initialize(token:, operation:, request_id:, realm: :app, now: Time.current,
                 jwks_client: BaseRelyingPartyJwksClient.new(surface: "app"))
    @token = token
    @operation = operation.to_s
    @request_id = request_id.to_s
    @realm = realm
    @audience = JumpRtSurface.issuer_origin(ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(realm))
    @jwks_client = jwks_client
    @now = now.to_i
  end

  public

  def call
    return invalid("token") unless valid_token?

    unverified, header = JWT.decode(token, nil, false)
    return invalid("header") unless valid_header?(header)
    return invalid("issuer") unless unverified.is_a?(Hash) &&
      unverified["iss"] == JumpRtSurface.return_origin("BASE_APP")

    key = jwks_client.public_key_for(kid: header.fetch("kid"))
    claims, = JWT.decode(token, key, true, decode_options)
    return invalid("claims") unless valid_claims?(claims)

    Result.new(status: :verified, claims: claims.freeze, reason: nil)
  rescue BaseRelyingPartyJwksClient::JwksUnavailable, BaseRelyingPartyJwksClient::InvalidKeySet => e
    Result.new(status: :unavailable, claims: nil, reason: e.class.name)
  rescue BaseRelyingPartyJwksClient::UnknownKid, JWT::DecodeError, OpenSSL::PKey::PKeyError, ArgumentError, TypeError
    invalid("signature")
  end

  private

  attr_reader :token, :operation, :request_id, :jwks_client, :now

  def valid_token?
    token.is_a?(String) && token.present? && token.ascii_only? && token.bytesize <= MAX_TOKEN_BYTES
  end

  def valid_header?(header)
    header.is_a?(Hash) && header["alg"] == ALGORITHM && header["typ"] == TOKEN_TYPE &&
      header["kid"].is_a?(String) && header["kid"].present? &&
      (header.keys.map(&:to_s) & FORBIDDEN_HEADERS).empty?
  end

  def decode_options
    {
      algorithms: [ALGORITHM],
      required_claims: BASE_CLAIMS,
      verify_expiration: true,
      verify_not_before: false,
      verify_iat: false,
      leeway: 0,
      verify_iss: true,
      iss: JumpRtSurface.return_origin("BASE_APP"),
      verify_aud: true,
      aud: @audience,
    }
  end

  def valid_claims?(claims)
    return false unless common_claims_valid?(claims)

    expected_attributes = RESULT_CLAIMS.dig(operation, claims["result"])
    if @realm == :org && operation == "step_up_account_status" && claims["result"] == "verified"
      expected_attributes = %w(security_mode_id sub)
    end
    return false unless expected_attributes
    return false unless claims.keys.sort == (BASE_CLAIMS + expected_attributes).sort

    result_attributes_valid?(claims)
  end

  def common_claims_valid?(claims)
    claims.is_a?(Hash) &&
      claims["iss"] == JumpRtSurface.return_origin("BASE_APP") &&
      claims["aud"] == @audience &&
      claims["operation"] == operation && claims["request_id"] == request_id &&
      claims["iat"].is_a?(Integer) && claims["exp"].is_a?(Integer) &&
      claims["exp"] - claims["iat"] == 60 && claims["iat"] <= now + 30 && claims["exp"] > now &&
      UUID_V4_PATTERN.match?(claims["jti"].to_s) && UUID_V4_PATTERN.match?(claims["request_id"].to_s)
  end

  def result_attributes_valid?(claims)
    if %w(
      settings_social_link_admission settings_social_link_candidate
      settings_passkey_admission settings_passkey_candidate
      first_method_admission first_email_candidate first_totp_candidate
      settings_totp_admission settings_totp_candidate
      settings_email_admission settings_email_candidate
      settings_telephone_admission settings_telephone_candidate
    ).include?(operation)
      return settings_enrollment_result_valid?(claims)
    end

    case [operation, claims["result"]]
    when ["credential_lookup", "credential"] then credential_result_valid?(claims)
    when ["passkey_identity_lookup", "resolved"] then @realm == :app && public_id?(claims["sub"])
    when ["passkey_identity_lookup", "not_active"] then @realm == :app
    when ["email_authentication_lookup", "deliverable"] then public_id?(claims["contact_ref"])
    when ["step_up_email_choices", "available"]
      valid_step_up_choices?(claims, 20, 320)
    when ["step_up_totp_choices", "available"]
      valid_step_up_choices?(claims, 2, 32)
    when ["step_up_totp_verify", "verified"]
      step_up_totp_verified?(claims)
    when ["step_up_account_status", "verified"]
      public_id?(claims["sub"]) && step_up_account_status_valid?(claims)
    when ["credential_commit",
          "verified",], ["social_authentication", "verified"], ["email_authentication_commit", "verified"],
         ["secret_authentication", "verified"], ["admission_account_status", "verified"]
      public_id?(claims["sub"]) && authentication_epoch_valid?(claims)
    when ["registration_start", "started"] then registration_started_valid?(claims)
    when ["registration_credential", "completed"]
      registration_completed_valid?(claims) && authentication_epoch_valid?(claims)
    when ["registration_start", "completed"]
      registration_completed_valid?(claims)
    else true
    end
  end

  def authentication_epoch_valid?(claims)
    epoch = claims["authentication_epoch"]
    epoch.is_a?(Integer) && epoch >= 0
  end

  def step_up_totp_verified?(claims)
    @realm == :app && public_id?(claims["sub"]) && public_id?(claims["credential_ref"]) &&
      claims["authentication_epoch"].is_a?(Integer) && claims["authentication_epoch"] >= 0
  end

  def valid_step_up_choices?(claims, limit, label_limit)
    return false unless @realm == :app && public_id?(claims["sub"])

    choices = claims["choices"]
    choices.is_a?(Array) && choices.size <= limit && choices.all? do |choice|
      choice.is_a?(Array) && choice.size == 2 && public_id?(choice.first) &&
        choice.last.is_a?(String) && choice.last.length <= label_limit
    end
  end

  def step_up_account_status_valid?(claims)
    mode = claims["security_mode_id"]
    return mode == SecurityModeConfigurable::ADVANCED if @realm == :org

    methods = claims["available_methods"]
    SecurityModeConfigurable::MODES.include?(mode) && claims["authentication_epoch"].is_a?(Integer) &&
      claims["authentication_epoch"] >= 0 && methods.is_a?(Array) &&
      (methods - %w(passkey email_otp totp)).empty? && methods.uniq == methods
  end

  def credential_result_valid?(claims)
    public_id?(claims["sub"]) &&
      claims["credential_record"].is_a?(String) && claims["credential_record"].ascii_only? &&
      claims["credential_record"].bytesize.between?(1, 16_384) &&
      claims["sign_count"].is_a?(Integer) && claims["sign_count"].between?(0, MAX_SIGN_COUNT)
  end

  def settings_enrollment_result_valid?(claims)
    return false unless @realm == :app

    case [operation, claims["result"]]
    when ["settings_social_link_admission", "admitted"]
      social_link_admission_valid?(claims)
    when ["settings_social_link_candidate", "candidate_received"]
      social_link_flow_valid?(claims["flow"], version: 2) &&
        claims["result_ref"].is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(claims["result_ref"])
    when ["settings_social_link_candidate", "cancelled"], ["settings_social_link_candidate", "refused"]
      social_link_flow_valid?(claims["flow"], version: 2)
    when ["first_method_admission", "admitted"], ["settings_totp_admission", "admitted"],
         ["settings_email_admission", "admitted"], ["settings_telephone_admission", "admitted"]
      public_id?(claims["sub"]) && claims["deadline"].is_a?(Integer) && claims["deadline"] > now
    when ["settings_passkey_admission", "admitted"]
      settings_passkey_admission_valid?(claims)
    when ["settings_passkey_candidate", "candidate_received"], ["first_email_candidate", "candidate_received"],
         ["first_totp_candidate", "candidate_received"], ["settings_totp_candidate", "candidate_received"],
         ["settings_email_candidate", "candidate_received"], ["settings_telephone_candidate", "candidate_received"]
      claims["result_ref"].is_a?(String) && /\A[0-9a-f]{64}\z/.match?(claims["result_ref"])
    else false
    end
  end

  def social_link_admission_valid?(claims)
    public_id?(claims["sub"]) && %w(google apple).include?(claims["provider"]) &&
      claims["expires_at"].is_a?(String) && Time.iso8601(claims["expires_at"]).to_i > now &&
      social_link_flow_valid?(claims["flow"], version: 1)
  end

  def social_link_flow_valid?(flow, version:)
    flow.is_a?(Hash) && flow.keys.sort == %w(id version) &&
      public_id?(flow["id"]) && flow["version"].is_a?(Integer) && flow["version"] == version
  end

  def settings_passkey_admission_valid?(claims)
    excluded = claims["excluded_credentials"]
    @realm == :app && public_id?(claims["sub"]) && base64url_size?(claims["user_handle"], 64) &&
      claims["deadline"].is_a?(Integer) && claims["deadline"] > now &&
      excluded.is_a?(Array) && excluded.size <= 10 && excluded.all? { |id| base64url_size?(id, 1023) }
  end

  def registration_started_valid?(claims)
    public_id?(claims["sub"]) && claims["sub"] == claims["registration_id"] &&
      base64url_size?(claims["user_handle"], 64) && claims["deadline"].is_a?(Integer) && claims["deadline"] > now
  end

  def registration_completed_valid?(claims)
    public_id?(claims["sub"]) && claims["sub"] == claims["registration_id"]
  end

  def public_id?(value)
    value.is_a?(String) && ClientAuthCredentialRecordJwt::SUBJECT_FORMATS.fetch(@realm).match?(value)
  end

  def base64url_size?(value, max_bytes)
    return false unless value.is_a?(String) && BASE64URL_PATTERN.match?(value)

    Base64.urlsafe_decode64(value).bytesize.between?(1, max_bytes)
  rescue ArgumentError
    false
  end

  def invalid(reason)
    Result.new(status: :invalid, claims: nil, reason:)
  end
end
