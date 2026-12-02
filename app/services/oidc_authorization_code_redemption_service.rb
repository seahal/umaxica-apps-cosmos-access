# typed: false
# frozen_string_literal: true

require "base64"
require "digest"

class OidcAuthorizationCodeRedemptionService < ApplicationService
  Realm = Data.define(
    :surface, :transaction, :code, :context, :challenge, :root, :device, :grant, :grant_issuance, :root_id,
  )
  REALMS = {
    "client" => Realm.new(
      "app", ClientOidcAuthorizationTransaction, ClientOidcAuthorizationCode, ClientOidcParContext,
      ClientOidcAuthorizationPkceChallenge, ClientToken, ClientDeviceSession, OpAppGrant,
      ClientOidcGrantIssuance, :client_token_id,
    ),
    "operator" => Realm.new(
      "org", OperatorOidcAuthorizationTransaction, OperatorOidcAuthorizationCode, OperatorOidcParContext,
      OperatorOidcAuthorizationPkceChallenge, OperatorToken, OperatorDeviceSession, OpOrgGrant,
      OperatorOidcGrantIssuance, :operator_token_id,
    ),
  }.freeze

  def self.enabled_client?(client:, client_id:, resource_type:)
    client && client.client_id == client_id && OidcClientRegistry.par_client?(client, resource_type:)
  end
  public_class_method :enabled_client?
  CODE_PATTERN = /\A[A-Za-z0-9_-]{43}\z/

  class TokenIssuanceError < StandardError; end
  REPLAY_REVOCATION_PERIOD = 15.minutes

  Result =
    Data.define(
      :success, :token_response, :error, :error_description, :access_expires_at, :refresh_expires_at, :dpop_nonce,
    ) do
      def success? = success
    end

  def initialize(code:, redirect_uri:, client_id:, code_verifier:, client:, dpop_proof:, token_endpoint_uri:,
                 request_method:, expected_resource_type:, request_id: nil)
    super()
    @code = code
    @redirect_uri = redirect_uri
    @client_id = client_id
    @code_verifier = code_verifier
    @client = client
    @dpop_proof = dpop_proof
    @token_endpoint_uri = token_endpoint_uri
    @request_method = request_method
    @expected_resource_type = expected_resource_type
    @realm = REALMS[expected_resource_type]
    @request_id = request_id
  end

  public

  def call
    unless enabled_client?
      audit_refusal("client_mismatch")
      return failure("unauthorized_client", "client is not enabled for authorization-code exchange")
    end
    return refuse_exchange("invalid_code") unless valid_code_format?

    unless valid_exchange_parameters?
      audit_refusal("redirect_uri_mismatch")
      return failure("invalid_grant", "authorization code binding is invalid")
    end

    candidate = find_candidate
    return refuse_exchange("invalid_code") unless candidate

    proof = verify_dpop(candidate.par_context&.dpop_jkt)
    if proof.is_a?(Result)
      audit_refusal("dpop_check_failed") unless proof.error == "use_dpop_nonce"
      return proof
    end

    redeem(candidate.id, Digest::SHA256.digest(code), proof.jkt)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    log_failure("oidc.authorization_code.grant_issuance_failed", e)
    failure("server_error", "token issuance failed")
  rescue TokenIssuanceError, RpSession::IssuanceRejected => e
    log_failure("oidc.authorization_code.token_issuance_failed", e)
    failure("server_error", "token issuance failed")
  rescue ActiveRecord::ActiveRecordError, PG::Error => e
    log_failure("oidc.authorization_code.persistence_unavailable", e)
    failure("temporarily_unavailable", "authorization service is unavailable")
  rescue AuthenticationContextValue::UnknownContextError => e
    log_failure("oidc.authorization_code.authentication_context_invalid", e)
    failure("server_error", "token issuance failed")
  end

  # The admission writer has already authenticated the exact sender and locked the
  # subject, authorization and pending reservation. Keep the ordinary claim and
  # refresh issuance in that transaction without creating a redeemable code.
  def self.issue_activated_base_grant!(transaction:, root:, dpop_jkt:, decision_time:)
    activation_issuer(transaction).issue_activated_base_grant!(transaction:, root:, dpop_jkt:, decision_time:)
  end

  def self.reissue_activated_base_id_token!(transaction:, root:, grant:, decision_time:)
    activation_issuer(transaction).reissue_activated_base_id_token!(transaction:, root:, grant:, decision_time:)
  end

  def self.activation_issuer(transaction)
    client = OidcClientRegistry.find!(transaction.client_id)
    resource_type = (transaction.surface == "app") ? "client" : "operator"
    new(
      code: nil, redirect_uri: transaction.redirect_uri, client_id: client.client_id, code_verifier: nil,
      client:, dpop_proof: nil, token_endpoint_uri: nil, request_method: nil, expected_resource_type: resource_type,
    )
  end
  public_class_method :issue_activated_base_grant!, :reissue_activated_base_id_token!
  private_class_method :activation_issuer

  def issue_activated_base_grant!(transaction:, root:, dpop_jkt:, decision_time:)
    raise TokenIssuanceError, "invalid activated authorization" unless enabled_client?

    transaction.reload(lock: true)
    device = root.device_session_record
    raise TokenIssuanceError, "activated root is not usable" unless live_root?(transaction, root, device, decision_time)

    result = redeem_grant_locked!(transaction:, root:, device:, dpop_jkt:, decision_time:)
    raise TokenIssuanceError, "activated authorization grant was refused" unless result.success?

    grant = realm.grant_issuance.includes(:grant).find_by!(authorization_transaction: transaction).grant
    [grant, result]
  end

  def reissue_activated_base_id_token!(transaction:, root:, grant:, decision_time:)
    issue_id_token(
      transaction:, grant:, amr: [root.established_authentication_method],
      id_expires_at: [decision_time + OidcIdTokenIssuer::TOKEN_TTL, root.absolute_session_expiry].min, decision_time:,
    )
  end

  private

  attr_reader :code, :redirect_uri, :client_id, :code_verifier, :client, :dpop_proof,
              :token_endpoint_uri, :request_method, :expected_resource_type, :realm

  def enabled_client?
    self.class.enabled_client?(client:, client_id:, resource_type: expected_resource_type)
  end

  def valid_code_format?
    code.is_a?(String) && CODE_PATTERN.match?(code)
  end

  def valid_exchange_parameters?
    redirect_uri.is_a?(String) && OidcClientRegistry.valid_redirect_uri?(
      client_id, redirect_uri, resource_type: expected_resource_type,
    )
  end

  def find_candidate
    digest = Digest::SHA256.digest(code)
    realm.code.connection_class_for_self.connected_to(role: :writing) do
      authorization_code =
        realm.code.uncached do
          realm.code.find_by(code_digest: digest)
        end
      next unless authorization_code

      realm.transaction.uncached do
        realm.transaction.includes(:authorization_code, :pkce_challenge, :par_context)
          .find_by(id: authorization_code.transaction_id)
      end
    end
  end

  def verify_dpop(expected_jkt)
    return failure("invalid_dpop_proof", "DPoP proof is required") if dpop_proof.blank?
    return failure("invalid_request", "authorization code is invalid") unless
      expected_jkt == "" || canonical_jkt?(expected_jkt)
    return failure("invalid_request", "token endpoint is unavailable") if token_endpoint_uri.blank?

    proof = DpopProofVerifier.new(
      proof_jwt: dpop_proof,
      request_method: request_method,
      request_uri: token_endpoint_uri,
      resource_type: expected_resource_type,
      record_jti: true,
      require_nonce: true,
    ).call
    if proof.error.in?(%w(nonce_required nonce_invalid))
      return failure("invalid_dpop_proof", "DPoP proof key does not match authorization request") unless
        proof.jkt.present? && (expected_jkt == "" ||
          ActiveSupport::SecurityUtils.secure_compare(proof.jkt, expected_jkt))

      nonce = DpopNonceService.generate(
        resource_type: expected_resource_type, jkt: expected_jkt.presence || proof.jkt,
        htm: request_method, htu: token_endpoint_uri,
      )
      return failure("use_dpop_nonce", "a fresh DPoP nonce is required", dpop_nonce: nonce)
    end
    return failure("invalid_dpop_proof", "DPoP proof is invalid") unless proof.valid?
    return failure("invalid_dpop_proof", "DPoP proof key does not match authorization request") unless
      expected_jkt == "" || ActiveSupport::SecurityUtils.secure_compare(proof.jkt, expected_jkt)

    proof
  end

  def redeem(transaction_id, code_digest, dpop_jkt)
    result =
      realm.transaction.connection_class_for_self.connected_to(role: :writing) do
        realm.transaction.transaction do
          redeem_locked(transaction_id:, code_digest:, dpop_jkt:)
        end
      end

    result || failure("invalid_grant", "authorization code is invalid")
  end

  def redeem_locked(transaction_id:, code_digest:, dpop_jkt:)
    transaction = realm.transaction.lock.find_by(id: transaction_id)
    code_row = realm.code.lock.find_by(transaction_id:, code_digest:)
    context = realm.context.find_by(transaction_id:)
    challenge = realm.challenge.find_by(oidc_authorization_transaction_id: transaction_id)
    decision_time = realm.transaction.database_now

    return refuse_exchange("invalid_code") unless transaction && code_row
    return refuse_exchange("exchange_binding_mismatch") unless
      transaction_matches_exchange?(transaction) && registered_redirect_uri?(transaction.redirect_uri)
    return refuse_exchange("dpop_check_failed") unless context && valid_par_context?(context, dpop_jkt)
    return refuse_exchange("pkce_check_failed") unless
      challenge && valid_pkce_challenge?(challenge) && valid_code_verifier?(challenge)

    if transaction.authorization_grant_redeemed_at.present?
      return refuse_replay(transaction, code_row, decision_time)
    end
    return invalid_grant unless current_authorization_state?(transaction, decision_time) &&
      code_window_valid?(code_row, decision_time) && authentication_evidence_valid?(transaction)

    if transaction.intent == "step_up"
      return redeem_step_up_locked!(transaction:, code_row:, dpop_jkt:)
    end
    return invalid_grant if step_up_redirect?(transaction)

    redeem_sign_in_locked!(transaction:, code_row:, dpop_jkt:)
  end

  def refuse_replay(transaction, code_row, now)
    return refuse_exchange("step_up_code_replay") if transaction.intent == "step_up"
    return refuse_exchange("code_replay_window_closed") if now >= code_row.expires_at + REPLAY_REVOCATION_PERIOD

    issuance = realm.grant_issuance.find_by(authorization_transaction_id: transaction.id)
    grant = realm.grant.find_by(id: issuance.grant_id) if issuance
    if grant && !grant.revoked?
      OpAuthorityStopCommitter.stop_grant(
        grant:, cause: "token_revocation", principal_public_id: grant.subject_public_id,
        authority_evidence_ref: "authorization_code_replay:#{transaction.id}",
      )
    end
    refuse_exchange("authorization_code_replay")
  end

  def redeem_sign_in_locked!(transaction:, code_row:, dpop_jkt:)
    candidate = realm.root.find_by(
      public_id: transaction.browser_session_ref,
      subject_public_id: transaction.actor_ref,
    )
    device = candidate && realm.device.lock.find_by(
      id: candidate.device_session_id,
      subject_public_id: candidate.subject_public_id,
    )
    root = device && realm.root.lock.find_by(id: candidate.id, device_session_id: device.id)

    decision_time = realm.transaction.database_now
    return invalid_grant unless current_authorization_state?(transaction, decision_time) &&
      code_window_valid?(code_row, decision_time) && live_root?(transaction, root, device, decision_time)

    redeem_grant_locked!(
      transaction:, root:, device:, dpop_jkt:, decision_time:,
    )
  end

  def valid_code_verifier?(challenge)
    OidcPkce.verify(
      code_verifier: code_verifier,
      code_challenge: challenge.code_challenge,
      code_challenge_method: challenge.code_challenge_method,
    )
  end

  def redeem_step_up_locked!(transaction:, code_row:, dpop_jkt:)
    return invalid_grant unless step_up_redirect?(transaction) && transaction.acr == OidcAuthorizeRequestResolver::STEP_UP_ACR

    model = (realm.surface == "app") ? ClientOidcStepUpBinding : OperatorOidcStepUpBinding
    link = model.includes(:step_up_ceremony_transaction).find_by(authorization_transaction_id: transaction.id)
    return invalid_grant unless link

    candidate = realm.root.find_by(public_id: transaction.browser_session_ref, subject_public_id: transaction.actor_ref)
    live = BaseStepUpSessionBinding.call(resource_type: expected_resource_type, client_id:, current_root: candidate)
    now = realm.transaction.database_now
    return invalid_grant unless live && live.grant.id == link.grant_id &&
      valid_step_up_ceremony?(link.step_up_ceremony_transaction, transaction, live.root) &&
      current_authorization_state?(transaction, now) && code_window_valid?(code_row, now)

    return invalid_grant unless claim_authorization_grant_locked?(transaction)

    issue_step_up_tokens(transaction:, root: live.root, grant: live.grant, dpop_jkt:, now:)
  end

  def step_up_redirect?(transaction)
    expected = AuthBoundaryAuthorityMap::BASE_STEP_UP_CALLBACK_PATHS[client_id]
    expected.present? && URI.parse(transaction.redirect_uri).path == expected
  end

  def valid_step_up_ceremony?(ceremony, transaction, root)
    ceremony&.consumed? && ceremony.purpose == "step_up" &&
      ceremony.actor_ref == transaction.actor_ref && ceremony.session_ref == root.public_id &&
      ceremony.verified_at == transaction.authenticated_at &&
      BaseStepUpMethodPolicy::METHODS.any? do |(surface, _mode), methods|
        surface == realm.surface && methods[ceremony.method.to_sym] == transaction.auth_method
      end
  end

  def issue_step_up_tokens(transaction:, root:, grant:, dpop_jkt:, now:)
    access_expires_at = [now + SecurityTokenLifetimes::OIDC_ACCESS_JWT_TTL, root.absolute_session_expiry].min
    id_expires_at = [now + OidcIdTokenIssuer::TOKEN_TTL, root.absolute_session_expiry].min
    validate_token_expiries!(decision_time: now, access_expires_at:, id_expires_at:)
    scopes = transaction.scope.to_s.split
    amr = [transaction.auth_method]
    access_token = issue_access_token(transaction:, root:, grant:, dpop_jkt:, scopes:, amr:, access_expires_at:)
    id_token = issue_id_token(transaction:, grant:, amr:, id_expires_at:, decision_time: now)
    raise TokenIssuanceError, "required step-up token output is blank" unless access_token.present? && id_token.present?

    response = {
      access_token:,
      token_type: "DPoP",
      expires_in: (access_expires_at - now).to_i,
      id_token:,
      scope: transaction.scope,
    }
    return success(response, access_expires_at, nil) unless realm.surface == "app"

    refresh_token, refresh_expires_at = grant.stage_step_up_refresh_token!(now:)
    response[:refresh_token] = refresh_token
    response[:refresh_token_expires_in] = (refresh_expires_at - now).to_i
    success(response, access_expires_at, refresh_expires_at)
  end

  def redeem_grant_locked!(transaction:, root:, device:, dpop_jkt:, decision_time:)
    previous_grant = realm.grant.lock.find_by(device_session_id: device.id, oidc_client_id: client_id, revoked_at: nil)
    return invalid_grant unless login_grant_retirable?(previous_grant, transaction, decision_time)

    return invalid_grant unless claim_authorization_grant_locked?(transaction)

    previous_grant&.update!(revoked_at: decision_time)

    grant, access_token, access_expires_at, id_token = issue_grant_and_tokens(
      transaction:, root:, device:, dpop_jkt:, decision_time:,
    )
    raise TokenIssuanceError, "required token output is blank" unless
      grant && access_token.present? && id_token.present? && access_expires_at.to_i > decision_time.to_i

    realm.grant_issuance.create!(authorization_transaction: transaction, grant:)
    refresh_deadline = [decision_time + RefreshTokenable::REFRESH_TTL, root.absolute_session_expiry].min
    refresh_token = grant.issue_refresh_token!(expires_at: refresh_deadline, now: decision_time)
    refresh_expires_at = grant.refresh_token_expires_at
    refresh_lifetime = (refresh_expires_at - decision_time).to_i
    raise TokenIssuanceError,
          "required refresh token output is invalid" if refresh_token.blank? || !refresh_lifetime.positive?

    success(
      {
        refresh_token:,
        refresh_token_expires_in: refresh_lifetime,
        access_token: access_token,
        token_type: "DPoP",
        expires_in: (access_expires_at - decision_time).to_i,
        id_token: id_token,
        scope: transaction.scope,
      },
      access_expires_at, refresh_expires_at,
    )
  end

  def claim_authorization_grant_locked?(transaction)
    transaction.claim_authorization_grant_locked!
  rescue ArgumentError => e
    raise unless e.message == "authorization transaction expired"

    false
  end

  def transaction_matches_exchange?(transaction)
    scopes = transaction.scope.to_s.split
    transaction.client_id == client_id && transaction.surface == realm.surface &&
      transaction.response_type == "code" && transaction.redirect_uri == redirect_uri &&
      scopes.include?("openid") && (scopes - client.allowed_scopes).empty?
  end

  def current_authorization_state?(transaction, now)
    transaction.consumed? && transaction.base_finalized? && transaction.authorization_grant_redeemed_at.nil? &&
      transaction.expires_at > now && transaction.login_challenge_expires_at > now
  end

  def code_window_valid?(code_row, now)
    code_row.issued_at <= now && code_row.expires_at > now &&
      code_row.expires_at <= code_row.issued_at + 60.seconds
  end

  def valid_pkce_challenge?(challenge)
    challenge.code_challenge_method == "S256" && challenge.code_challenge.to_s.match?(/\A[A-Za-z0-9_-]{43}\z/)
  end

  def authentication_evidence_valid?(transaction)
    transaction.actor_ref.present? && transaction.authenticated_at.present?
  end

  def registered_redirect_uri?(uri)
    OidcClientRegistry.valid_redirect_uri?(client_id, uri, resource_type: expected_resource_type)
  end

  def valid_par_context?(context, expected_jkt)
    return false unless context.issuer == OidcIssuer.for_resource_type(expected_resource_type) &&
      context.realm == realm.surface

    if context.dpop_jkt == ""
      canonical_jkt?(expected_jkt)
    else
      canonical_jkt?(context.dpop_jkt) && ActiveSupport::SecurityUtils.secure_compare(context.dpop_jkt, expected_jkt)
    end
  end

  def live_root?(transaction, root, device, now)
    root && device && root.active_status?(now) && root.absolute_session_expiry > now && device.usable? &&
      root.device_session_id == device.id && root.subject_public_id == device.subject_public_id &&
      root.subject_public_id == transaction.actor_ref && root.authentication_event_at == transaction.authenticated_at &&
      root.authentication_epoch.is_a?(Integer) && root.authentication_epoch >= 0 &&
      valid_authentication_profile?(transaction, root)
  end

  def valid_authentication_profile?(transaction, root)
    if realm.surface == "org"
      return transaction.auth_method == "webauthn" && transaction.acr == "aal2" &&
          root.established_authentication_method == "passkey" && root.strict_authentication_context_value.normal?
    end

    BaseAppFapiAuthenticationProfile.matches?(
      oidc_method: transaction.auth_method, acr: transaction.acr,
      ceremony_method: root.established_authentication_method,
    )
  end

  def login_grant_retirable?(grant, transaction, now)
    return true unless grant

    if grant.refresh_token_digest.present? && grant.oidc_auth_time.present? &&
        transaction.authenticated_at > grant.oidc_auth_time
      return true
    end

    access_expiry = grant.oidc_access_token_max_expires_at
    return false if grant.refresh_token_expires_at.blank? ||
      grant.refresh_token_expires_at > now || access_expiry.blank? ||
      access_expiry + SecurityTokenLifetimes::OIDC_ACCESS_JWT_CLOCK_LEEWAY_SECONDS > now

    true
  end

  def issue_grant_and_tokens(transaction:, root:, device:, dpop_jkt:, decision_time:)
    scopes = transaction.scope.to_s.split
    session_expiry = root.absolute_session_expiry
    access_expires_at = [decision_time + SecurityTokenLifetimes::OIDC_ACCESS_JWT_TTL, session_expiry].min
    id_expires_at = [decision_time + OidcIdTokenIssuer::TOKEN_TTL, session_expiry].min
    validate_token_expiries!(decision_time:, access_expires_at:, id_expires_at:)
    amr = [root.established_authentication_method]

    grant = create_grant(
      transaction:, root:, device:, dpop_jkt:, scopes:, access_expires_at:, amr:,
    )
    access_token = issue_access_token(
      transaction:, root:, grant:, dpop_jkt:, scopes:, amr:, access_expires_at:,
    )
    id_token = issue_id_token(
      transaction:, grant:, amr:, id_expires_at:, decision_time:,
    )
    [grant, access_token, access_expires_at, id_token]
  end

  def validate_token_expiries!(decision_time:, access_expires_at:, id_expires_at:)
    return if access_expires_at > decision_time && id_expires_at > decision_time &&
      access_expires_at.to_i > decision_time.to_i && id_expires_at.to_i > decision_time.to_i

    raise TokenIssuanceError, "token expiry is exhausted"
  end

  def create_grant(transaction:, root:, device:, dpop_jkt:, scopes:, access_expires_at:, amr:)
    realm.grant.create!(
      realm.root_id => root.id,
      :device_session_id => device.id,
      :oidc_client_id => client_id,
      :oidc_jti => SecureRandom.uuid,
      :oidc_scope => scopes.join(" "),
      :oidc_auth_time => transaction.authenticated_at,
      :oidc_acr => transaction.acr,
      :oidc_amr => JSON.generate(amr),
      :oidc_nonce => transaction.nonce,
      :oidc_access_token_max_expires_at => access_expires_at,
      :refresh_token_expires_at => access_expires_at,
      :dpop_jkt => dpop_jkt,
      :authentication_epoch => root.authentication_epoch,
    )
  end

  def issue_access_token(transaction:, root:, grant:, dpop_jkt:, scopes:, amr:, access_expires_at:)
    AuthenticationTokenService.encode(
      nil,
      host: OidcIssuer.host_for_resource_type(expected_resource_type),
      session_public_id: root.public_id,
      base_session_public_id: root.public_id,
      oidc_sid: grant.public_id,
      oidc_jti: SecureRandom.uuid,
      resource_type: expected_resource_type,
      expires_at: access_expires_at,
      scopes: scopes,
      acr: transaction.acr,
      amr: amr,
      dpop_jkt: dpop_jkt,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(expected_resource_type),
      issuer: OidcIssuer.for_resource_type(expected_resource_type),
      audiences: [client.aud],
      subject: root.subject_public_id,
      auth_time: transaction.authenticated_at,
      client_id: client_id,
      authentication_context: root.strict_authentication_context_value.to_s,
    )
  end

  def issue_id_token(transaction:, grant:, amr:, id_expires_at:, decision_time:)
    OidcIdTokenIssuer.call(
      resource_type: expected_resource_type,
      client: client,
      nonce: transaction.nonce,
      issued_at: decision_time,
      expires_at: id_expires_at,
      acr: transaction.acr,
      amr: amr,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_id_token(
        resource_type: expected_resource_type,
        algorithm: client.id_token_signed_response_alg,
      ),
      issuer: OidcIssuer.for_resource_type(expected_resource_type),
      subject: transaction.actor_ref,
      sid: grant.public_id,
      authentication_epoch: (grant.authentication_epoch if realm.surface == "app"),
      auth_time: transaction.authenticated_at,
      step_up: transaction.intent == "step_up",
    )
  end

  def canonical_jkt?(value)
    return false unless value.is_a?(String) && value.match?(/\A[A-Za-z0-9_-]{43}\z/)

    decoded = Base64.urlsafe_decode64("#{value}=")
    decoded.bytesize == 32 && Base64.urlsafe_encode64(decoded, padding: false) == value
  rescue ArgumentError
    false
  end

  def success(token_response, access_expires_at, refresh_expires_at)
    Result.new(
      success: true,
      token_response: token_response,
      error: nil,
      error_description: nil,
      access_expires_at: access_expires_at,
      refresh_expires_at:,
      dpop_nonce: nil,
    )
  end

  def invalid_grant
    failure("invalid_grant", "authorization code is invalid")
  end

  def refuse_exchange(reason)
    audit_refusal(reason)
    invalid_grant
  end

  def audit_refusal(reason)
    AuthenticationSecurityEventEmitter.emit(
      "authorization.failure", reason:, request_id: @request_id, realm: realm&.surface,
    )
  end

  def log_failure(event_name, error)
    Rails.logger.error(JitLogEvent.format(event_name, error_class: error.class.name))
  end

  def failure(error, description, dpop_nonce: nil)
    Result.new(
      success: false,
      token_response: nil,
      error: error,
      error_description: description,
      access_expires_at: nil,
      refresh_expires_at: nil,
      dpop_nonce: dpop_nonce,
    )
  end
end
