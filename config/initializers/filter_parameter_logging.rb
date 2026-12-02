# typed: false
# frozen_string_literal: true

require Rails.root.join("lib/observability_redactor").to_s

Rails.application.config.filter_parameters += %i(
  fb
  attestation_json h3_envelope h3_reference
  attempt_ref result_ref link_challenge link_handoff
  passw
  email
  telephone
  birthdate
  secret
  identifier
  credential
  recovery_code
  otp
  token
  jwt
  authorization
  cookie
  _key
  keyset
  jwk
  jwks
  pem
  certificate
  crypt
  salt
  ssn
  cvv
  cvc
  oauth_code
  authorization_code
  request_uri
  original_location
  dpop
  dpop_proof
  dpop_jkt
  code_challenge
  code_verifier
  cf-turnstile-response
  turnstile_response
  nonce
  assertion
  entry_ref
  toggle_ref
  toggle_handoff
  previous_state
  binding_ref
  confirmation_ref
  transaction_ref
  restart_of
  sid
  digest
  result
  social_ceremony_result
  step_up_ceremony_result
  step_up_ceremony_grant
  session_id
  auth_ceremony_session_ref
  auth_email_otp_generation
  sign_up_flow_ref
  sign_up_otp_counter
  contact_ceremony_transaction_ref
  contact_otp_counter
  logout_intent_proof
  credential_id
  smtp_password
  aws_ses_smtp_password
)

Rails.application.config.filter_parameters += [
  ObservabilityRedactor::WEBAUTHN_FIELD_PATTERN,
  lambda do |key, value, params|
    if key.to_s == "id" && value.is_a?(String) && ObservabilityRedactor.webauthn_credential_payload?(params)
      value.replace(ObservabilityRedactor::REDACTED)
    end
  end,
  /\Areference\z/i,
  /\A[hs]\z/i,
  /\Ader\z/i,
  /\Art\z/i,
  /\Apt\z/i,
  /\Acode\z/i,
  /(?:\A|_)uid\z/i,
  /\Astate\z/i,
  /\Aceremony\z/i,
]
