# typed: false
# frozen_string_literal: true

require "timeout"

module SignOidcLogout
  extend ActiveSupport::Concern

  include BrowserNavigationRequest

  OIDC_LOGOUT_REQUEST_SESSION_KEY = :oidc_logout_request
  OIDC_LOGOUT_COMPLETED_SESSION_KEY = :oidc_logout_completed
  OIDC_LOGOUT_PROTOCOL_PARAMETERS = %i(
    id_token_hint logout_request client_id post_logout_redirect_uri state ui_locales
  ).freeze
  OIDC_LOGOUT_REALMS = {
    "app" => { device: ClientDeviceSession,
               grant: OpAppGrant,
               operation: ClientOidcLogoutOperation,
               stop: OpAppAuthorityStop,
               root_key: :client_token_id,
               resource_type: "client", },
    "org" => { device: OperatorDeviceSession,
               grant: OpOrgGrant,
               operation: OperatorOidcLogoutOperation,
               stop: OpOrgAuthorityStop,
               root_key: :operator_token_id,
               resource_type: "operator", },
  }.freeze

  private

  def confirm_oidc_end_session_logout
    pending_request = oidc_logout_pending_request
    unless pending_request
      if session[OIDC_LOGOUT_COMPLETED_SESSION_KEY] == true && current_session_public_id.blank?
        clear_oidc_logout_browser!
        return render_oidc_already_signed_out
      end
      return render_oidc_end_session_failure
    end

    unless pending_request.confirmation_nonce == params[:logout_confirmation_nonce]
      return render_oidc_end_session_forbidden
    end

    if oidc_protocol_logout?(pending_request.source) && pending_request.root_public_id.nil?
      return confirm_unbound_oidc_logout(pending_request)
    end

    confirm_bound_oidc_logout(pending_request)
  end

  def confirm_bound_oidc_logout(pending_request)
    device_class = oidc_logout_realm.fetch(:device)
    device =
      device_class.connection_class_for_self.connected_to(role: :writing) do
        device_class.find_by(public_id: pending_request.device_session_public_id)
      end
    return render_oidc_end_session_failure unless device

    current_root = current_session
    return render_oidc_end_session_forbidden unless bound_oidc_logout_root_matches?(pending_request, current_root)

    current_device = current_root&.device_session_record
    return render_oidc_end_session_forbidden if current_device && current_device.id != device.id

    if bound_oidc_logout_revoked?(pending_request, current_root, device)
      clear_oidc_logout_browser!
      return render_oidc_already_signed_out
    end
    if pending_request.source == "no_hint" && !current_device&.usable?
      return finish_oidc_logout_without_session(pending_request)
    end
    return render_oidc_end_session_forbidden unless current_device && current_device.id == device.id

    complete_bound_oidc_logout(pending_request, root: current_root, device: current_device)
  end

  def bound_oidc_logout_root_matches?(pending, root)
    return true if root.nil? || root.public_id == pending.root_public_id

    # A refresh-only binding may follow the exact rotation performed by this confirmation.
    pending.refresh_cookie_binding && @browser_refresh_root_ids == [pending.root_public_id, root.public_id]
  end

  def complete_bound_oidc_logout(pending, root:, device:)
    if pending.source == "id_token_hint"
      grant = pending_oidc_logout_hint_grant(pending, device) if device.usable?
      return refuse_pending_oidc_logout! unless grant
    end

    if pending.refresh_cookie_binding
      if pending.source == "id_token_hint" && grant&.public_id != pending.grant_public_id
        return refuse_pending_oidc_logout!
      end

      pending.root_public_id = root.public_id
      store_oidc_logout_operation!(pending, root:, grant:, expires_at: pending.expires_at)
      pending.refresh_cookie_binding = nil
      session[OIDC_LOGOUT_REQUEST_SESSION_KEY] = pending.to_h.stringify_keys.compact
    end

    return cancel_oidc_logout!(pending, device:, root:) if params[:decision] == "cancel"

    perform_oidc_end_session_logout(pending, device:, root:)
  end

  def bound_oidc_logout_revoked?(pending, root, device)
    device.revoked? || (root.nil? && persisted_oidc_root_state(token_class, pending.root_public_id) == :revoked)
  end

  def confirm_unbound_oidc_logout(pending)
    root = current_session
    device = root&.device_session_record
    unless device&.usable?
      return refuse_pending_oidc_logout! if pending.source == "id_token_hint"

      return finish_oidc_logout_without_session(pending)
    end
    return render_oidc_end_session_forbidden if params[:decision] == "cancel"

    if pending.source == "id_token_hint"
      grant = pending_oidc_logout_hint_grant(pending, device)
      return refuse_pending_oidc_logout! unless grant
    end

    pending.root_public_id = root.public_id
    pending.device_session_public_id = device.public_id
    pending.grant_public_id = grant&.public_id
    store_oidc_logout_operation!(pending, root:, grant:, expires_at: pending.expires_at)
    payload = pending.to_h.stringify_keys.compact
    session[OIDC_LOGOUT_REQUEST_SESSION_KEY] = payload
    perform_oidc_end_session_logout(pending, device:, root:)
  end

  def pending_oidc_logout_hint_grant(pending, device)
    oidc_logout_hint_grant(client_id: pending.client_id, sid: pending.hint_sid, subject: pending.hint_sub, device:)
  end

  def refuse_pending_oidc_logout!
    session.delete(OIDC_LOGOUT_REQUEST_SESSION_KEY)
    render_oidc_end_session_forbidden
  end

  def finish_oidc_logout_without_session(result)
    session.delete(OIDC_LOGOUT_REQUEST_SESSION_KEY)
    return render_oidc_already_signed_out if result.post_logout_redirect_uri.blank?

    redirect_to_registered_logout_return(result)
  end

  def oidc_protocol_logout?(source)
    %w(id_token_hint no_hint).include?(source.to_s)
  end

  def handle_oidc_end_session_request
    return head(:bad_request) if params[:logout_challenge].present?
    return refuse_oidc_logout_entry!(:invalid_navigation) if oidc_logout_invalid_get_navigation?

    @oidc_end_session_request = OidcEndSessionRequest.call(params: params, request: request)
    return render_oidc_end_session_error(@oidc_end_session_request) if @oidc_end_session_request.error?

    root = oidc_logout_entry_root
    device = root&.device_session_record
    result = @oidc_end_session_request
    grant = resolve_oidc_logout_entry_grant(result, device)
    unless oidc_protocol_logout?(result.source)
      if result.source == OidcEndSessionRequest::SOURCE_ID_TOKEN_HINT
        return refuse_oidc_logout_entry!(@op_browser_session_failure_reason || :unusable_device) unless device&.usable?
        return refuse_oidc_logout_entry!(:grant_mismatch) unless grant
      elsif !device&.usable?
        return complete_no_hint_logout_without_op_session!(result)
      end
    end

    stage_oidc_logout_request(result, root:, device:, grant:)
  end

  def oidc_logout_entry_root
    return current_session unless request.get? || request.head?

    # Only inspect the refresh credential here. Rotation and authority checks belong to POST.
    root = resolve_op_browser_session(extract_access_token(AuthenticationCookieName.access)).root
    return root if root || !browser_refresh_cookie_present?

    token_from_refresh_cookie.tap { |refresh_root| @oidc_logout_refresh_cookie_binding = true if refresh_root }
  end

  def resolve_oidc_logout_entry_grant(result, device)
    return unless result.source == OidcEndSessionRequest::SOURCE_ID_TOKEN_HINT && device&.usable?

    oidc_logout_hint_grant(client_id: result.client_id, sid: result.sid, subject: result.subject, device:)
  end

  def stage_oidc_logout_request(result, root:, device:, grant:)
    if oidc_logout_operation_model(result.client_id, grant&.public_id, result.state) &&
        !oidc_logout_root_matches_grant?(grant, root)
      return refuse_oidc_logout_entry!(:root_mismatch)
    end

    pending = oidc_logout_pending_request
    if pending
      if pending_oidc_logout_request_matches?(pending, result, root:, device:, grant:)
        return render_oidc_confirmation_page!
      end
      unless replaceable_protocol_oidc_logout_request?(pending, result, root:, device:, grant:)
        return refuse_oidc_logout_entry!(:pending_request_mismatch)
      end
    end

    confirmation_nonce = SecureRandom.hex(16) if pending
    store_oidc_logout_request!(result, root:, device:, grant:, confirmation_nonce:)
    if root && result.post_logout_redirect_uri.present?
      return redirect_to(sign_out_edit_path(ri: params[:ri]), status: :see_other)
    end

    render_oidc_confirmation_page!
  end

  # Errors the authority stop can raise from storage or from its own refusal. Anything else is a
  # programming error and propagates.
  OIDC_LOGOUT_STOP_ERRORS = [ActiveRecord::ActiveRecordError, OpAuthorityStopCommitter::Refused].freeze

  def perform_oidc_end_session_logout(result, device:, root:)
    prepare_sign_out_completion_notice!
    precondition_failed = false
    begin
      logout = AuthenticationLogoutCurrentSession.new(
        token: root, token_class: token_class,
        session_public_id: device.public_id, reason: "oidc_rp_initiated_logout", cause: "rp_initiated_logout",
        cascade_device_session_tokens: false, revoke_device_session: false,
        authority_evidence_ref: oidc_logout_stop_evidence(result),
        precondition: -> {
          root.reload.public_id == result.root_public_id &&
            !root.revoked? && root.device_session_id == device.id &&
            device.reload.usable? && device.public_id == result.device_session_public_id &&
            mark_oidc_logout_operation_stopped!(result)
        },
      )
      logout.call
      record_logout_audit(root)
    rescue AuthenticationLogoutCurrentSession::CommitOutcomeUnknown => e
      log_oidc_logout_failure("commit_unknown", e)
      return render_sign_out_indeterminate!
    rescue AuthenticationLogoutCurrentSession::PreconditionFailed => e
      log_oidc_logout_failure("precondition_failed", e)
      precondition_failed = true
    rescue ActiveRecord::ActiveRecordError, OpAuthorityStopCommitter::Refused, PG::Error => e
      log_oidc_logout_failure("stop_failed", e)
    end

    case persisted_oidc_root_state(root.class, root.public_id)
    when :revoked
      if precondition_failed
        clear_oidc_logout_browser!
        return render_oidc_already_signed_out
      end
      finish_oidc_committed_logout(result)
    when :active
      precondition_failed ? render_oidc_end_session_forbidden : render_oidc_stop_failure
    when :unknown
      render_sign_out_indeterminate!
    else
      raise RuntimeError, "unexpected logout root state"
    end
  end

  def cancel_oidc_logout!(result, device:, root:)
    model = oidc_logout_operation_model(result.client_id, result.grant_public_id, result.state)
    return render_oidc_end_session_forbidden unless model && result.post_logout_redirect_uri.present?

    cancelled =
      model.connection_class_for_self.connected_to(role: :writing) do
        model.transaction do
          device.lock!
          next false unless device.usable? && root.reload.currently_usable?

          transition_oidc_logout_operation!(model, result, "cancelled")
        end
      end
    return render_oidc_end_session_forbidden unless cancelled

    session.delete(OIDC_LOGOUT_REQUEST_SESSION_KEY)
    redirect_to_registered_logout_return(result)
  rescue ActiveRecord::ActiveRecordError, PG::Error => e
    log_oidc_logout_failure("cancel_outcome_unknown", e)
    render_sign_out_indeterminate!
  end

  def oidc_logout_cancel_label
    pending = oidc_logout_pending_request
    return unless pending && pending.post_logout_redirect_uri.present?
    return unless oidc_logout_operation_model(pending.client_id, pending.grant_public_id, pending.state)

    I18n.t("actions.cancel")
  end

  def mark_oidc_logout_operation_stopped!(result)
    model = oidc_logout_operation_model(result.client_id, result.grant_public_id, result.state)
    return true unless model

    transition_oidc_logout_operation!(model, result, "stopped")
  end

  def transition_oidc_logout_operation!(model, result, outcome)
    operation = model.lock.find_by(
      operation_digest: oidc_logout_stop_evidence(result).delete_prefix("oidc_logout:"),
      root_public_id: result.root_public_id, outcome: "pending",
    )
    return false unless operation&.expires_at&.future?

    operation.update!(outcome:)
    true
  end

  def oidc_logout_root_matches_grant?(grant, root)
    grant[oidc_logout_realm.fetch(:root_key)] == root.id || grant.device_session_id == root.device_session_id
  end

  def oidc_logout_operation_model(client_id, sid, state)
    return unless client_id == "base-#{sign_surface_name}-ww" && sid.present? &&
      state.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(state)

    oidc_logout_realm.fetch(:operation)
  end

  def oidc_logout_stop_evidence(result)
    return "oidc_rp_initiated_logout" if result.grant_public_id.blank? || result.state.blank?

    OidcLogoutOperation.evidence_ref(
      realm: sign_surface_name, client_id: result.client_id, sid: result.grant_public_id, state: result.state,
    )
  end

  def finish_logout_notifications?(result)
    model = oidc_logout_operation_model(result.client_id, result.grant_public_id, result.state)
    return true unless model

    stop_class = oidc_logout_realm.fetch(:stop)
    stop_class.connection_class_for_self.connected_to(role: :writing) do
      stop = stop_class.find_by(authority_evidence_ref: oidc_logout_stop_evidence(result))
      next false unless stop

      Timeout.timeout(5) do
        OpOutboxDispatchJob.perform_now(realm: sign_surface_name, stop_id: stop.id)
        wait_for_logout_notifications(stop)
      end
    end
  rescue Timeout::Error, ActiveRecord::ActiveRecordError, PG::Error => e
    log_oidc_logout_failure("notification_outcome_unknown", e)
    false
  end

  def wait_for_logout_notifications(stop)
    pending = OpAuthorityStopReference.participant_status_id("pending")
    abandoned = OpOutboxDispatchJob::ABANDONED_DELIVERY
    unfinished = stop.participants.where(status_id: pending, last_outcome: "none")
      .or(stop.participants.where(last_outcome: abandoned))

    stop.class.uncached do
      loop do
        # This bounded poll intentionally reads the same rows after another worker may commit.
        outcomes =
          if defined?(Prosopite)
            Prosopite.pause { unfinished.pluck(:last_outcome) }
          else
            unfinished.pluck(:last_outcome)
          end
        return false if outcomes.include?(abandoned)
        return true if outcomes.empty?

        # Another worker may have claimed the single delivery attempt before this request.
        Kernel.sleep(0.05)
      end
    end
  end

  def finish_oidc_committed_logout(result)
    return render_sign_out_indeterminate! unless finish_logout_notifications?(result)

    clear_oidc_logout_browser!
    if result.post_logout_redirect_uri.present?
      redirect_to_registered_logout_return(result)
    else
      issue_sign_out_notice!
      redirect_to(oidc_logout_completed_path(ri: result.legacy_ri || params[:ri]), status: :see_other)
    end
  rescue ActiveRecord::ActiveRecordError, PG::Error, Umaxica::Valkey::Error => e
    log_oidc_logout_failure("committed_presentation_failed", e)
    render_oidc_signed_out
  end

  def clear_oidc_logout_browser!
    clear_auth_cookies!
    Actor.clear
    reset_session
    session[OIDC_LOGOUT_COMPLETED_SESSION_KEY] = true
  end

  def complete_no_hint_logout_without_op_session!(result)
    unless result.source == OidcEndSessionRequest::SOURCE_NO_HINT && result.post_logout_redirect_uri.present?
      return refuse_oidc_logout_entry!(@op_browser_session_failure_reason || :unusable_device)
    end

    # Never clear OP auth cookies or reset the Rails session on a GET request that presented no
    # usable OP session: cross-site navigations omit SameSite=Strict auth cookies, so emitting
    # cookie deletions or resetting session here would allow cross-site Logout CSRF.
    redirect_to_registered_logout_return(result)
  end

  def oidc_logout_invalid_get_navigation?
    return false unless request.get? || request.head?

    mode = request.headers["Sec-Fetch-Mode"].to_s
    (mode.present? && mode != "navigate") ||
      framed_destination_request? ||
      speculative_navigation_request?
  end

  def persisted_oidc_root_state(root_class, root_public_id)
    root_class.connection_class_for_self.connected_to(role: :writing) do
      persisted = root_class.find_by(public_id: root_public_id)
      raise ActiveRecord::RecordNotFound, "logout root no longer exists" unless persisted

      persisted.revoked? ? :revoked : :active
    end
  rescue ActiveRecord::ActiveRecordError => e
    log_oidc_logout_failure("root_state_unreadable", e)
    :unknown
  end

  def render_oidc_stop_failure
    render_oidc_logout_notice(
      title: I18n.t("sign.shared.sign_out.unavailable_title"),
      description: I18n.t("sign.shared.sign_out.unavailable_description"),
      status: :internal_server_error,
    )
  end

  def log_oidc_logout_failure(outcome, error)
    Rails.logger.warn(
      JitLogEvent.format(
        "oidc.logout", realm: sign_surface_name, outcome: outcome,
                       error_class: error.class.name,
      ),
    )
  end

  def render_oidc_logout_completion
    @sign_out_notice = consume_sign_out_notice
    render oidc_logout_completion_template, status: :ok
  end

  def render_oidc_end_session_confirmation
    render :show, status: :ok
  end

  def render_oidc_confirmation_page!
    @sign_out_confirmation_page = true
    render_oidc_end_session_confirmation
  end

  def render_oidc_already_signed_out
    render_oidc_logout_notice(
      title: I18n.t("sign.shared.sign_out.completed_title"),
      description: I18n.t("sign.shared.sign_out.already_signed_out"),
      status: :ok,
    )
  end

  def render_oidc_logout_notice(title:, description:, status:)
    render_oidc_logout_result_page(title:, description:, status:)
  end

  def oidc_logout_completion_template
    :show
  end

  def render_oidc_end_session_error(result)
    Rails.logger.warn(
      JitLogEvent.format(
        "oidc.logout.request_refused", realm: sign_surface_name, error: result.error_code,
                                       error_description: result.error_description,
      ),
    )
    if request.format.json?
      render json: { error: result.error_code, error_description: result.error_description },
             status: :bad_request
    else
      Rails.logger.info(
        JitLogEvent.format(
          "oidc.logout", realm: sign_surface_name, outcome: "invalid_request", error_code: result.error_code,
        ),
      )
      render_oidc_logout_notice(
        title: I18n.t("sign.shared.sign_out.title"),
        description: I18n.t("sign.shared.sign_out.invalid_request"),
        status: :bad_request,
      )
    end
  end

  def render_oidc_end_session_forbidden
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    response.headers["Expires"] = "0"
    response.headers["Referrer-Policy"] = SignOutNotice::SIGN_OUT_REFERRER_POLICY
    render plain: I18n.t("sign.shared.sign_out.forbidden_description"), status: :forbidden
  end

  def refuse_oidc_logout_entry!(reason)
    Rails.logger.info(JitLogEvent.format("oidc.logout.entry_refused", realm: sign_surface_name, reason:))
    render_oidc_end_session_forbidden
  end

  def render_oidc_end_session_failure
    if request.format.json?
      render json: { error: "unprocessable_content", error_description: "logout completion is stale" },
             status: :unprocessable_content
    else
      render plain: I18n.t("sign.shared.sign_out.stale_description"), status: :unprocessable_content
    end
  end

  def oidc_logout_pending_request_present?
    session.key?(OIDC_LOGOUT_REQUEST_SESSION_KEY)
  end

  OidcLogoutPendingRequest = Struct.new(
    :client_id, :device_session_public_id, :grant_public_id, :post_logout_redirect_uri, :state, :ui_locales, :legacy_ri,
    :expires_at, :root_public_id, :source, :hint_sid, :hint_sub, :confirmation_nonce, :refresh_cookie_binding,
    keyword_init: true,
  )

  def oidc_logout_pending_request
    payload = session[OIDC_LOGOUT_REQUEST_SESSION_KEY]
    return unless payload.is_a?(Hash)

    expires_at = parse_oidc_logout_request_time(payload["expires_at"])
    return unless expires_at.present? && expires_at > Time.current

    OidcLogoutPendingRequest.new(**payload.symbolize_keys)
  end

  def pending_oidc_logout_request_matches?(pending, result, root:, device:, grant:)
    if oidc_protocol_logout?(pending.source)
      return false if root && pending.root_public_id &&
        (pending.root_public_id != root.public_id || pending.device_session_public_id != device&.public_id)
      if pending.root_public_id && oidc_logout_confirmation_continuation?(result, grant)
        return true
      end

      return pending.source == result.source.to_s &&
          pending.hint_sid == result.sid && pending.hint_sub == result.subject &&
          pending_oidc_logout_protocol_parameters_match?(pending, result)
    end

    return false unless pending.root_public_id == root&.public_id

    return false unless pending.device_session_public_id == device&.public_id
    return true if oidc_logout_confirmation_continuation?(result, grant)

    pending.grant_public_id == grant&.public_id && pending_oidc_logout_protocol_parameters_match?(pending, result)
  end

  def replaceable_protocol_oidc_logout_request?(pending, result, root:, device:, grant:)
    return false unless request.get? && oidc_protocol_logout?(pending.source) &&
      oidc_protocol_logout?(result.source)
    return false unless pending.client_id.present? && pending.client_id == result.client_id
    return false if root && result.source == OidcEndSessionRequest::SOURCE_ID_TOKEN_HINT && grant.nil?
    return true if pending.root_public_id.nil?

    [pending.root_public_id, pending.device_session_public_id, pending.grant_public_id] ==
      [root&.public_id, device&.public_id, grant&.public_id]
  end

  def pending_oidc_logout_protocol_parameters_match?(pending, result)
    pending.client_id == result.client_id &&
      pending.post_logout_redirect_uri == result.post_logout_redirect_uri &&
      pending.state == result.state &&
      pending.ui_locales == result.ui_locales &&
      pending.legacy_ri == result.legacy_ri
  end

  def oidc_logout_confirmation_continuation?(result, grant)
    result.source == OidcEndSessionRequest::SOURCE_NO_HINT && grant.nil? &&
      request.query_parameters.keys.all? { |key| %w(ri lx).include?(key) } &&
      OIDC_LOGOUT_PROTOCOL_PARAMETERS.none? { |key| params[key].present? }
  end

  def store_oidc_logout_request!(result, root:, device:, grant:, confirmation_nonce:)
    session.delete(OIDC_LOGOUT_COMPLETED_SESSION_KEY)
    payload = oidc_logout_request_payload(result, root: root, device: device, grant: grant)
    payload["confirmation_nonce"] = confirmation_nonce if confirmation_nonce
    expires_at = parse_oidc_logout_request_time(payload.fetch("expires_at"))
    if @oidc_logout_refresh_cookie_binding
      payload["refresh_cookie_binding"] = true
    else
      store_oidc_logout_operation!(result, root:, grant:, expires_at:)
    end
    session[OIDC_LOGOUT_REQUEST_SESSION_KEY] = payload
  end

  def store_oidc_logout_operation!(result, root:, grant:, expires_at:)
    model = oidc_logout_operation_model(result.client_id, grant&.public_id, result.state)
    return unless model

    evidence = OidcLogoutOperation.evidence_ref(
      realm: sign_surface_name, client_id: result.client_id, sid: grant.public_id, state: result.state,
    )
    model.connection_class_for_self.connected_to(role: :writing) do
      model.create_or_find_by!(operation_digest: evidence.delete_prefix("oidc_logout:")) do |operation|
        operation.root_public_id = root.public_id
        operation.outcome = "pending"
        operation.expires_at = expires_at
      end
    end
  end

  def oidc_logout_request_payload(result, root:, device:, grant:)
    {
      "source" => (result.source.to_s if oidc_protocol_logout?(result.source)),
      "hint_sid" => (result.sid if oidc_protocol_logout?(result.source)),
      "hint_sub" => (result.subject if oidc_protocol_logout?(result.source)),
      "client_id" => result.client_id,
      "device_session_public_id" => device&.public_id,
      "root_public_id" => root&.public_id,
      "grant_public_id" => grant&.public_id,
      "post_logout_redirect_uri" => result.post_logout_redirect_uri,
      "state" => result.state,
      "ui_locales" => result.ui_locales,
      "legacy_ri" => result.legacy_ri,
      "expires_at" => 5.minutes.from_now.iso8601,
    }.compact
  end

  def parse_oidc_logout_request_time(value)
    Time.zone.iso8601(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  def oidc_logout_realm
    OIDC_LOGOUT_REALMS.fetch(sign_surface_name)
  end

  def oidc_logout_hint_grant(client_id:, sid:, subject:, device:)
    realm = oidc_logout_realm
    grant_class = realm.fetch(:grant)
    grant_class.connection_class_for_self.connected_to(role: :writing) do
      grant = grant_class.find_by(public_id: sid, oidc_client_id: client_id)
      return unless grant && grant.device_session_id == device.id

      return unless subject == device.subject_public_id.to_s

      grant
    end
  end

  def redirect_to_registered_logout_return(result)
    # Only validated end-session results or their browser-bound pending copies reach this return.
    redirect_to(post_logout_redirect_uri_with_state(result), allow_other_host: true, status: :see_other)
  end

  def post_logout_redirect_uri_with_state(result)
    return result.post_logout_redirect_uri if result.state.blank?

    uri = URI.parse(result.post_logout_redirect_uri)
    query = Rack::Utils.parse_nested_query(uri.query.to_s)
    query["state"] = result.state
    uri.query = query.to_query
    uri.to_s
  end

  def sign_surface_name
    controller_path.split("/").second
  end
end
