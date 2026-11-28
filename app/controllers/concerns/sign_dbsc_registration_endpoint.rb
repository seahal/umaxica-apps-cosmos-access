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

    root = dbsc_token_record
    return dispatch_dbsc_request unless root

    ActiveRecord::Base.connected_to(role: :writing) do
      root.class.transaction do
        device = root.device_session_record
        device.lock!
        root.lock!
        unless root.active_status? && device.usable? && device.current_refresh_token_id == root.id &&
            dbsc_presented_refresh_still_valid?(root)
          head :unauthorized
          return
        end
        @dbsc_locked_root = root
        dispatch_dbsc_request
      end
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

  def dbsc_token_record
    @dbsc_locked_root || token_from_refresh_cookie || current_session
  end

  def dispatch_dbsc_request
    if dbsc_session_id_header.present?
      handle_bound_cookie_refresh
    else
      handle_registration
    end
  end

  def dbsc_presented_refresh_still_valid?(root)
    secret = cookies[AuthenticationCookieName.refresh]
    return true if secret.blank?

    parsed = token_class.parse_refresh_token(secret)
    parsed && parsed.first == root.public_id && root.refresh_token_digest_matches?(parsed.last)
  end

  def token_from_refresh_cookie
    refresh_plain = cookies[AuthenticationCookieName.refresh].to_s
    parsed = token_class.parse_refresh_token(refresh_plain)
    return unless parsed

    refresh_public_id, verifier = parsed
    root = find_refresh_token_record(refresh_public_id)
    return unless root&.refresh_token_digest_matches?(verifier)
    return unless root.active_status? && root.device_session_record.usable?
    return unless root.device_session_record.current_refresh_token_id == root.id

    root
  end

  def handle_registration
    result = DbscRegistrationService.call(
      record: dbsc_token_record,
      proof: DbscHeaderParser.string_value(dbsc_response_header),
      expected_audience: dbsc_endpoint_url,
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
      render json: { error: "DBSC registration failed", error_code: result[:error_code] },
             status: :unprocessable_content
    end
  end

  def handle_bound_cookie_refresh
    token_record = dbsc_token_record
    return head :unauthorized if token_record.blank?

    session_id = DbscHeaderParser.string_value(dbsc_session_id_header)
    return head :bad_request if session_id.blank?

    proof = dbsc_response_header
    return head :forbidden unless token_record.dbsc_session_id.present? &&
      session_id == token_record.dbsc_session_id

    return refuse_dbsc_refresh_with_challenge(token_record) if proof.blank?

    result = DbscVerificationService.call(
      record: token_record, session_id: session_id, proof: DbscHeaderParser.string_value(proof),
      expected_audience: dbsc_endpoint_url,
    )
    unless result[:ok]
      if @dbsc_browser_without_csrf_token && %w(missing_challenge challenge_expired
                                                challenge_mismatch).include?(result[:error_code])
        return refuse_dbsc_refresh_with_challenge(token_record)
      end

      return render json: { error: "DBSC verification failed", error_code: result[:error_code] },
                    status: :unprocessable_content
    end

    result.fetch(:challenge).destroy!
    issue_dbsc_cookie_for!(token_record)
    head :no_content
  end

  def refuse_dbsc_refresh_with_challenge(root)
    # A browser without a cached challenge receives a refusal and retries with a signed proof.
    return head :forbidden if @dbsc_browser_without_csrf_token && request.headers["Sec-Secure-Session-Id"].blank?

    challenge = issue_dbsc_challenge_for!(root, purpose: "renewal")
    return head :forbidden unless challenge

    value = DbscHeaderSerializer.challenge(challenge: challenge.challenge, session_id: root.dbsc_session_id)
    response.set_header(AuthIoKeys::Headers::DBSC_CHALLENGE, value)
    response.set_header(AuthIoKeys::Headers::SECURE_DBSC_CHALLENGE, value)
    Rails.logger.info(JitLogEvent.format("dbsc.challenge.issued", request_path: request.path))
    head :forbidden
  end

  def dbsc_cookie_attributes_string
    # Must match the attributes the server actually sets in set_dbsc_cookie! (auth_cookie_options
    # => SameSite=Strict). The DBSC-bound cookie is host-only and only travels on the same-origin
    # refresh request, so Strict is correct and keeps the browser-maintained cookie aligned with
    # the ADR (auth/DBSC cookies are Strict).
    [
      "Path=/",
      ("Secure" if Rails.env.production?),
      "HttpOnly",
      "SameSite=Strict",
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
