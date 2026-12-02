# typed: false
# frozen_string_literal: true

module SignDbscRegistrationEndpoint
  extend ActiveSupport::Concern
  include DbscRequestLogging
  include DbscCanonicalUrl

  public

  def create
    log_dbsc_request_observability!
    response.set_header("Cache-Control", "no-store")

    if dbsc_session_id_header.present?
      handle_bound_cookie_refresh
    else
      handle_registration
    end
  end

  private

  def ensure_json_request
    request.format = :json
  end

  def require_authenticity_token_for_unsafe_request!
    return super unless protect_against_forgery? && request.post? && action_name == "create"

    if sec_fetch_site_value == "same-origin" && valid_request_origin?
      @dbsc_browser_without_csrf_token = !any_authenticity_token_valid?
    elsif sec_fetch_site_value == "cross-site"
      instrument_unverified_request
      handle_unverified_request
    else
      super
    end
  end

  def handle_csrf_failure
    event = dbsc_session_id_header.present? ? "dbsc.verification.refused" : "dbsc.registration.refused"
    log_dbsc_refusal(event, "csrf_failed")
    super
  end

  def with_locked_dbsc_root(root)
    ActiveRecord::Base.connected_to(role: :writing) do
      root.class.transaction do
        device = root.device_session_record
        device.lock!
        root.lock!
        yield root.active_status? && device.usable? && device.current_refresh_token_id == root.id
      end
    end
  end

  def dbsc_presented_refresh_still_valid?(root)
    secret = BrowserCredentialCookie.read(cookies, AuthenticationCookieName.refresh)
    return true if secret.nil?

    parsed = token_class.parse_refresh_token(secret)
    parsed && parsed.first == root.public_id && root.refresh_token_digest_matches?(parsed.last)
  end

  def dbsc_registration_cookies_match?(root)
    return false unless dbsc_presented_refresh_still_valid?(root)
    return false if cookies[AuthenticationCookieName.dbsc] && !valid_dbsc_cookie?(root)

    access = BrowserCredentialCookie.read(cookies, AuthenticationCookieName.access)
    access.nil? || resolve_op_browser_session(access).root&.id == root.id
  end

  def handle_registration
    proof = DbscHeaderParser.proof_value(dbsc_response_header)
    public_id = DbscProofVerifier.registration_root_public_id(proof)
    return refuse_dbsc_registration("invalid_registration_value") unless public_id

    root = find_refresh_token_record(public_id)
    return refuse_dbsc_registration("record_missing") unless root

    with_locked_dbsc_root(root) do |current|
      if !current
        refuse_dbsc_registration("inactive_root")
      elsif !dbsc_registration_cookies_match?(root)
        refuse_dbsc_registration("credential_mismatch")
      else
        register_dbsc_key(root, proof)
      end
    end
  end

  def register_dbsc_key(root, proof)
    result = DbscRegistrationService.call(
      record: root, proof: proof, expected_audience: dbsc_endpoint_url,
    )

    if result[:ok]
      token_record = result[:record]
      issue_dbsc_cookie_for!(token_record)
      render json: {
        session_identifier: result[:session_id],
        refresh_url: dbsc_endpoint_url,
        scope: {
          origin: request.base_url,
          include_site: false,
        },
        credentials: [
          {
            type: "cookie",
            name: AuthenticationCookieName.dbsc,
            attributes: dbsc_cookie_attributes_string,
          },
        ],
      }, status: :created
      Rails.logger.info(
        JitLogEvent.format("dbsc.registration.succeeded", request_path: request.path),
      )
    else
      refuse_dbsc_registration(result.fetch(:error_code))
    end
  end

  def refuse_dbsc_registration(error_code)
    log_dbsc_refusal("dbsc.registration.refused", error_code)
    render json: { error: "DBSC registration failed", error_code: error_code }, status: :unprocessable_content
  end

  def handle_bound_cookie_refresh
    root = token_from_refresh_cookie ||
      resolve_op_browser_session(extract_access_token(AuthenticationCookieName.access)).root
    return refuse_dbsc_refresh("record_missing", :unauthorized) unless root

    session_id = DbscHeaderParser.session_id_value(dbsc_session_id_header)
    return refuse_dbsc_refresh("invalid_session_id", :bad_request) if session_id.blank?

    with_locked_dbsc_root(root) do |current|
      if !current || !dbsc_presented_refresh_still_valid?(root)
        refuse_dbsc_refresh("inactive_or_changed_root", :unauthorized)
      elsif root.dbsc_session_id != session_id
        log_dbsc_refusal("dbsc.verification.refused", "stale_session_id")
        render json: { session_identifier: session_id, continue: false }
      else
        renew_dbsc_cookie(root, session_id)
      end
    end
  end

  def renew_dbsc_cookie(token_record, session_id)
    proof = dbsc_response_header
    return refuse_dbsc_refresh_with_challenge(token_record, "missing_proof") if proof.blank?

    result = DbscVerificationService.call(
      record: token_record, session_id: session_id, proof: DbscHeaderParser.proof_value(proof),
      expected_audience: dbsc_endpoint_url,
    )
    unless result[:ok]
      if @dbsc_browser_without_csrf_token && %w(missing_challenge challenge_expired
                                                challenge_mismatch).include?(result[:error_code])
        return refuse_dbsc_refresh_with_challenge(token_record, result.fetch(:error_code))
      end

      log_dbsc_refusal("dbsc.verification.refused", result[:error_code])
      return render json: { error: "DBSC verification failed", error_code: result[:error_code] },
                    status: :unprocessable_content
    end

    result.fetch(:challenge).destroy!
    issue_dbsc_cookie_for!(token_record)
    head :no_content
  end

  def refuse_dbsc_refresh(error_code, status)
    log_dbsc_refusal("dbsc.verification.refused", error_code)
    head status
  end

  def refuse_dbsc_refresh_with_challenge(root, error_code)
    # A browser without a cached challenge receives a refusal and retries with a signed proof.
    if @dbsc_browser_without_csrf_token && request.headers["Sec-Secure-Session-Id"].blank?
      return refuse_dbsc_refresh("missing_browser_session_header", :forbidden)
    end

    challenge = issue_dbsc_challenge_for!(root, purpose: "renewal")
    return refuse_dbsc_refresh("renewal_unavailable", :forbidden) unless challenge

    value = DbscHeaderSerializer.challenge(challenge: challenge.challenge, session_id: root.dbsc_session_id)
    response.set_header(AuthIoKeys::Headers::DBSC_CHALLENGE, value)
    response.set_header(AuthIoKeys::Headers::SECURE_DBSC_CHALLENGE, value)
    Rails.logger.info(JitLogEvent.format("dbsc.challenge.issued", request_path: request.path))
    refuse_dbsc_refresh(error_code, :forbidden)
  end

  # Error codes are fixed service vocabulary; proofs, challenges and session identifiers stay out.
  def log_dbsc_refusal(event, error_code)
    Rails.logger.info(JitLogEvent.format(event, request_path: request.path, error_code: error_code.to_s))
  end

  def dbsc_cookie_attributes_string
    # Chromium keeps a bound cookie only when its Set-Cookie attributes match these declared ones;
    # a mismatch makes it refresh again right after every 204. Derive them from the same options
    # set_dbsc_cookie! uses, so Secure (production, or any HTTPS request) cannot drift.
    options = AuthenticationCookieService.new(cookies, request).auth_cookie_options
    [
      "Path=#{options.fetch(:path)}",
      ("Secure" if options.fetch(:secure)),
      ("HttpOnly" if options.fetch(:httponly)),
      "SameSite=#{options.fetch(:same_site).to_s.capitalize}",
    ].compact.join("; ")
  end

  # Canonical (context-param-free) form of the subclass-provided dbsc_url. Used as the
  # DBSC proof audience and the advertised refresh URL so registration and refresh agree
  # byte-for-byte regardless of per-request context params. See DbscCanonicalUrl.
  def dbsc_endpoint_url
    @dbsc_endpoint_url ||= dbsc_canonical_url(dbsc_url)
  end

  def dbsc_session_id_header
    request.headers["Sec-Secure-Session-Id"].presence ||
      request.headers[AuthIoKeys::Headers::SECURE_DBSC_SESSION_ID].presence ||
      request.headers[AuthIoKeys::Headers::DBSC_SESSION_ID].presence
  end

  def dbsc_response_header
    request.headers[AuthIoKeys::Headers::SECURE_DBSC_RESPONSE].presence ||
      request.headers[AuthIoKeys::Headers::DBSC_RESPONSE].presence ||
      request.headers["Sec-Secure-Session-Response"].presence
  end

  # Subclasses must implement:
  #   def dbsc_url = <route helper returning full URL>
end
