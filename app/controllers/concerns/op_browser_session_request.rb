# frozen_string_literal: true

# Visa controllers supply resource_type, token_class, root_owner_id, token_dbsc_path,
# browser_risk_payload and write_browser_refresh_audit.
# Callbacks are registered explicitly by each AuthorityController.
module OpBrowserSessionRequest
  extend ActiveSupport::Concern
  include DbscCanonicalUrl

  class RefreshRefused < StandardError
    attr_reader :root

    public

    def initialize(root)
      @root = root
      super("browser refresh prerequisite refused")
    end
  end

  # A missing or expired DBSC cookie is not evidence of theft. The refresh is refused and the
  # browser must sign in again or complete a new DBSC challenge. The root stays usable.
  class RefreshReauthenticationRequired < StandardError
    attr_reader :root

    public

    def initialize(root)
      @root = root
      super("browser refresh requires a new sign-in")
    end
  end

  private

  def enforce_op_boundary_mode!
    head :forbidden unless self.class.authentication_mode_for(action_name) == :open
  end

  def with_request_actor_lifecycle
    Actor.clear
    yield
  ensure
    Actor.clear
  end

  def current_session
    return @current_session if defined?(@current_session)

    result = resolve_op_browser_session(extract_access_token(AuthenticationCookieName.access))
    if result.failure_reason == :missing_access_token && browser_refresh_cookie_present?
      credentials = refresh_access_token(cookies[AuthenticationCookieName.refresh])
      result =
        if credentials
          resolve_op_browser_session(credentials.fetch(:access_token))
        else
          OpBrowserSessionResolver::Result.new(root: nil, payload: nil, failure_reason: :invalid_refresh_token)
        end
    end
    @op_browser_session_failure_reason = result.failure_reason
    @current_session = result.root
  end

  def resolve_op_browser_session(access_token)
    OpBrowserSessionResolver.call(
      access_token: access_token, request_host: request.host,
      resource_type: resource_type, allow_expired: allow_expired_session_access?,
      authorization_scheme: request.authorization.to_s.split.first,
      dpop_proof: request.headers["DPoP"], request_method: request.request_method, request_uri: request.original_url,
    )
  end

  def browser_refresh_cookie_present?
    AuthAuthorizationHeader.access_token(request).blank? &&
      cookies[AuthenticationCookieName.refresh].present?
  end

  def logged_in? = current_session.present?

  def allow_expired_session_access? = false

  def current_session_public_id = current_session&.device_session&.public_id

  def extract_access_token(cookie_key)
    AuthAuthorizationHeader.access_token(request) || BrowserCredentialCookie.read(cookies, cookie_key)
  end

  def clear_auth_cookies!
    service = AuthenticationCookieService.new(cookies, request)
    service.clear_auth_cookies
    cookies.delete(AuthenticationCookieName.dbsc, service.auth_cookie_deletion_options)
    @current_session = nil
    Actor.clear
  end

  def set_dbsc_cookie!(value, expires_at:)
    options = AuthenticationCookieService.new(cookies, request).auth_cookie_options(expires: expires_at)
    cookies[AuthenticationCookieName.dbsc] = options.merge(value: value)
  end

  def issue_dbsc_cookie_for!(root, now: Time.current)
    expires_at = [now + SecurityTokenLifetimes::DBSC_COOKIE_TTL, root.absolute_session_expiry].min
    secret = SecureRandom.urlsafe_base64(32)
    credential = root.dbsc_credential || root.build_dbsc_credential
    credential.update!(secret_digest: SHA3::Digest::SHA3_384.digest(secret), expires_at: expires_at)
    set_dbsc_cookie!(secret, expires_at: expires_at)
  end

  def issue_dbsc_challenge_for!(root, purpose:, challenge_digest: nil)
    ActiveRecord::Base.connected_to(role: :writing) do
      root.with_lock do
        next if root.binding_method_dbsc? != (purpose == "renewal")

        challenge = root.dbsc_challenges.find_or_initialize_by(purpose: purpose)
        next challenge if purpose == "renewal" && challenge.persisted? && Time.current < challenge.expires_at

        challenge.update!(
          challenge: challenge_digest || SecureRandom.urlsafe_base64(32),
          expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now,
        )
        challenge
      end
    end
  end

  def issue_dbsc_registration_header_for(root)
    return unless root
    return if root.binding_method_dbsc?

    challenge = "#{root.public_id}.#{SecureRandom.urlsafe_base64(32)}"
    registration = issue_dbsc_challenge_for!(
      root, purpose: "registration", challenge_digest: DbscProofVerifier.registration_challenge_digest(challenge),
    )
    return unless registration && Time.current < registration.expires_at

    value = DbscHeaderSerializer.registration(path: token_dbsc_path, challenge: challenge)
    response.set_header(AuthIoKeys::Headers::DBSC_REGISTRATION, value)
    response.set_header(AuthIoKeys::Headers::SECURE_DBSC_REGISTRATION, value)
  end

  def find_refresh_token_record(public_id)
    return if public_id.blank?

    token_class.find_by(public_id: public_id)
  end

  def token_from_refresh_cookie
    parsed = token_class.parse_refresh_token(cookies[AuthenticationCookieName.refresh].to_s)
    return unless parsed

    public_id, verifier = parsed
    root = find_refresh_token_record(public_id)
    return unless root&.refresh_token_digest_matches?(verifier) && root.active_status?

    device = root.device_session_record
    root if device.usable? && device.current_refresh_token_id == root.id
  end

  def refresh_access_token(secret)
    network = OccurrenceHmac.network_hmac(request.remote_ip)
    result = AuthRefreshTokenIssuer.call(
      refresh_token: secret, resource_type: resource_type,
      precondition: ->(root) { verify_browser_refresh!(root) },
      response_builder: ->(root, raw) { build_browser_refresh(root, raw) },
    )
    unless result.success?
      clear_auth_cookies!
      reset_session
      return nil
    end

    credentials = result.response
    record_browser_refresh_effects(result.token, network: network)
    unless result.token.reload.active_status? && result.token.device_session_record.reload.usable?
      clear_auth_cookies!
      reset_session
      return nil
    end
    install_browser_refresh_cookies(result, credentials)
    issue_dbsc_registration_header_for(result.token)
    @browser_refresh_root_ids = [result.previous_token.public_id, result.token.public_id]
    credentials
  rescue RefreshReauthenticationRequired
    clear_auth_cookies!
    reset_session
    nil
  rescue RefreshRefused => e
    OpAuthorityStopCommitter.stop_root(
      root: e.root, cause: "risk", principal_public_id: e.root.subject_public_id,
      authority_evidence_ref: "browser_refresh_binding:#{e.root.public_id}",
    )
    clear_auth_cookies!
    reset_session
    nil
  end

  def install_browser_refresh_cookies(result, credentials)
    service = AuthenticationCookieService.new(cookies, request)
    options = service.auth_cookie_options
    cookies[AuthenticationCookieName.access] = options.merge(
      value: credentials.fetch(:access_token), expires: credentials.fetch(:access_expires_at),
    )
    cookies[AuthenticationCookieName.refresh] = options.merge(
      value: result.refresh_token, expires: result.token.absolute_session_expiry,
    )
  end

  def record_browser_refresh_effects(root, network:)
    payload = browser_risk_payload(root).merge(
      ip: request.remote_ip, user_agent: request.user_agent,
      request_id: request.request_id,
    )
    SignRiskEmitter.emit("refresh_rotated", **payload)
    device = root.device_session_record
    if network.present? && device.last_network_hmac != network
      changed = device.last_network_hmac.present?
      device.update!(last_network_hmac: network)
      SignRiskEmitter.emit("ip_change_detected", **payload, meta: { reason: "network_change" }) if changed
    end
    SignRiskEnforcer.call(root)
    write_browser_refresh_audit(root)
  end

  def verify_browser_refresh!(root)
    # AuthRefreshTokenIssuer invokes this only for the current, non-rotated root. Reuse detection
    # runs first and stops the whole device regardless of DBSC, legacy, unbound, or DPoP binding.
    reference = root.last_used_at || root.created_at
    raise RefreshRefused, root if reference < Time.current - SecurityTokenLifetimes.idle_ttl_for(resource_type)
    raise RefreshRefused, root unless browser_refresh_dpop_allowed?(root)
    raise RefreshReauthenticationRequired, root if dbsc_cookie_needs_reauthentication?(root)
    raise RefreshRefused, root unless browser_refresh_binding_allowed?(root)
  end

  def browser_refresh_dpop_allowed?(root)
    expected = root.dpop_jkt.presence || root.device_session_record.dpop_jkt.presence
    return true unless expected

    result = DpopProofVerifier.new(
      proof_jwt: request.headers["DPoP"], request_method: request.request_method,
      request_uri: request.original_url, resource_type: resource_type,
    ).call
    result.valid? && secure_browser_value?(expected, result.jkt)
  end

  def browser_refresh_binding_allowed?(root)
    if root.binding_method_dbsc?
      return root.dbsc_status_active? && root.dbsc_session_id.present? && valid_dbsc_cookie?(root)
    end
    return false unless root.binding_method_nothing? || root.binding_method_legacy?

    if root.binding_method_legacy? && root.dbsc_status_pending?
      issued = root.dbsc_challenge_issued_at
      root.downgrade_dbsc_status_to_nothing! if issued.nil? || issued <= Time.current - SecurityTokenLifetimes::DBSC_COOKIE_TTL
      return true
    end
    root.dbsc_status_nothing?
  end

  # Cookie absence and credential expiry are reauthentication. A presented secret that does not
  # match the stored digest stays a risk stop through browser_refresh_binding_allowed?.
  def dbsc_cookie_needs_reauthentication?(root)
    return false unless root.binding_method_dbsc?

    secret = BrowserCredentialCookie.read(cookies, AuthenticationCookieName.dbsc)
    return true if secret.blank?

    credential = root.dbsc_credential
    credential.present? && Time.current >= credential.expires_at
  end

  def valid_dbsc_cookie?(root)
    credential = root.dbsc_credential
    secret = BrowserCredentialCookie.read(cookies, AuthenticationCookieName.dbsc)
    return false unless credential && secret.present? && Time.current < credential.expires_at

    secure_browser_value?(credential.secret_digest, SHA3::Digest::SHA3_384.digest(secret))
  end

  def secure_browser_value?(expected, actual)
    expected.is_a?(String) && actual.is_a?(String) &&
      ActiveSupport::SecurityUtils.secure_compare(expected, actual)
  end

  def build_browser_refresh(root, _secret)
    expires_at = [Time.current + SecurityTokenLifetimes::AUTH_ACCESS_JWT_TTL, root.absolute_session_expiry].min
    token = SecurityJwtAuthAccessTokenCodec.encode(
      nil, host: request.host, resource_type: resource_type, subject: root_owner_id(root).to_s,
           session_public_id: root.device_session_record.public_id, oidc_jti: root.oidc_jti,
           dpop_jkt: root.dpop_jkt.presence || root.device_session_record.dpop_jkt.presence,
           expires_at: expires_at, auth_time: root.authentication_event_at,
           authentication_context: root.strict_authentication_context_value.to_s,
           jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
    )
    raise RuntimeError, "browser access token signing failed" if token.blank?

    { access_token: token, access_expires_at: expires_at }
  end
end
