# typed: false
# frozen_string_literal: true

# One-operation signed request to Governance's Base App credential authority.
module ClientAuthApiRequestJwt
  module_function

  TOKEN_TYPE = "base-auth-api-request+jwt"
  TTL_SECONDS = 60
  MAX_SIGN_COUNT = 4_294_967_295
  OPERATION_ATTRIBUTES = {
    "credential_lookup" => %w(credential_id),
    "credential_commit" => %w(credential_id sub auth_time user_verified user_present sign_count),
    "passkey_identity_lookup" => %w(identifier),
    "email_authentication_lookup" => %w(email),
    "admission_account_status" => %w(sub),
    "step_up_account_status" => %w(sub),
    "step_up_email_choices" => %w(sub),
    "step_up_email_deliver" => %w(sub contact_ref transaction_ref otp_code),
    "step_up_totp_choices" => %w(sub),
    "step_up_totp_verify" => %w(sub credential_ref otp_code),
    "email_authentication_commit" => %w(email contact_ref prf),
    "secret_authentication" => %w(identifier secret authorization_ref ceremony_id),
    "social_authentication" => %w(mth piss idf paud prf),
    "settings_social_link_admission" => %w(attempt_ref),
    "settings_social_link_candidate" => %w(attempt_ref sub provider outcome),
    "first_method_admission" => %w(attempt_ref cer method),
    "first_email_candidate" => %w(attempt_ref cer sub email),
    "settings_email_admission" => %w(attempt_ref cer),
    "settings_email_candidate" => %w(attempt_ref cer sub email),
    "settings_telephone_admission" => %w(attempt_ref cer),
    "settings_telephone_candidate" => %w(attempt_ref cer sub telephone),
    "first_totp_candidate" => %w(attempt_ref cer sub totp_seed totp_at),
    "settings_totp_admission" => %w(attempt_ref cer),
    "settings_totp_candidate" => %w(attempt_ref cer sub totp_seed totp_at),
    "settings_passkey_admission" => %w(attempt_ref cer),
    "settings_passkey_candidate" => %w(attempt_ref sub cer cid cpk uh cnt uv be bs crd),
    "registration_start" => %w(mth idf bdt prf cer browser_digest),
    "registration_cancellation" => %w(reg sub mth cer browser_digest),
    "registration_credential" => %w(reg sub mth cer browser_digest cid cpk uh cal cnt uv be bs trn aag crd),
  }.freeze

  AUTH_SURFACES = { app: "AUTH_APP", org: "AUTH_ORG" }.freeze
  ORG_OPERATIONS = %w(credential_lookup credential_commit step_up_account_status).freeze

  def issue(operation:, attributes:, realm: :app, now: Time.current, request_id: SecureRandom.uuid,
            jti: SecureRandom.uuid)
    surface = AUTH_SURFACES.fetch(realm)
    if realm == :org && ORG_OPERATIONS.exclude?(operation.to_s)
      raise ArgumentError, "unsupported Org authentication API operation"
    end

    expected_attributes =
      OPERATION_ATTRIBUTES.fetch(operation.to_s) do
        raise ArgumentError, "unsupported authentication API operation"
      end
    normalized_attributes = attributes.stringify_keys
    if operation.to_s == "settings_social_link_candidate"
      outcome = normalized_attributes["outcome"]
      unless %w(verified cancelled refused).include?(outcome)
        raise ArgumentError, "unsupported settings social link outcome"
      end

      expected_attributes += %w(provider_issuer provider_subject provider_audience) if outcome == "verified"
    end
    raise ArgumentError, "authentication API attributes do not match the operation" unless
      normalized_attributes.keys.sort == expected_attributes.sort
    if operation.to_s == "credential_commit" &&
        !(normalized_attributes.fetch("sign_count").is_a?(Integer) &&
          normalized_attributes.fetch("sign_count").between?(0, MAX_SIGN_COUNT))
      raise ArgumentError, "invalid passkey sign count"
    end

    issuer = JumpRtSurface.issuer_origin(surface)
    audience = JumpRtSurface.return_origin("BASE_APP")
    claims = {
      "iss" => issuer,
      "aud" => audience,
      "iat" => now.to_i,
      "exp" => now.to_i + TTL_SECONDS,
      "jti" => jti,
      "request_id" => request_id,
      "operation" => operation.to_s,
    }.merge(normalized_attributes)
    JitSecurityJwtKeyring.encode(claims, typ: TOKEN_TYPE, issuer_id: JitSecurityJwtRegistry.surface(surface).id)
  end
end
