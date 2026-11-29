# typed: false
# frozen_string_literal: true

module BaseFapiAuthAdmission
  extend ActiveSupport::Concern
  include ::AuthCeremonySidCookie
  include ::BrowserNavigationRequest
  include ::DefaultNoStore
  include ::FqdnAvailabilityGate
  include ::RateLimit

  ADMISSION_PURPOSE = "authentication_handoff"
  SESSION_KEY = "base_fapi_admission_entry_ref"
  REGISTRATION_SIGN_IN_KEY = "base_fapi_registration_sign_in_ref"

  public

  def show
    return render_invalid unless document_navigation_request? && valid_entry_ref_parameter?

    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: admission_surface, reference: entry_ref)
    return render_invalid unless valid_admission_binding?(binding)

    if binding.redeemed?
      if !step_up_admission? && binding.purpose == ADMISSION_PURPOSE &&
          !AdmissionCurfewValue.for(binding).within?
        return render_expired_admission_page(binding)
      end
      return resume_admission_page!(binding) if current_session_is_admitted_binding?(binding)

      if !step_up_admission? && binding.purpose == ADMISSION_PURPOSE &&
          !AdmissionCurfewValue.for(binding).within?
        return render_expired_admission_page(binding)
      end

      return render_invalid
    end

    if binding.attached?
      return render_invalid unless current_session_matches_attached_binding?(binding)
      return redirect_to_visa_confirmation!(binding) unless binding.confirmed?

      redeem_admission!(binding)
    else
      attach_browser_session!(binding)
    end
  rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError,
         AuthAdmissionBinding::InvalidTransition, AuthCeremonySession::InvalidTransition,
         ActionController::ParameterMissing
    return if render_expired_admission_on_error

    render_invalid
  rescue Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError, GovernanceLookupUnavailableError
    render_admission_unavailable
  end

  private

  def step_up_admission? = false

  def valid_admission_binding?(binding)
    if step_up_admission?
      return binding.purpose == "step_up_handoff" && binding.parent_kind == :step_up_ceremony_transaction
    end

    binding.purpose == ADMISSION_PURPOSE && binding.parent_kind == :authorization_transaction &&
      BaseAuthAdmissionCoordinator.base_fapi_authorization_parent?(
        binding.authorization_transaction, surface: admission_surface,
      )
  end

  def apply_login_security_headers
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    policy = request.content_security_policy.clone
    policy.script_src(:none)
    policy.frame_ancestors(:none)
    policy.base_uri(:none)
    policy.form_action(:self)
    request.content_security_policy = policy
  end

  def refuse_speculative_navigation
    return unless speculative_navigation_request?

    render_invalid
  end

  def valid_entry_ref_parameter?
    pairs = URI.decode_www_form(request.query_string)
    pairs.count { |name, _| name == "entry_ref" } == 1 &&
      entry_ref.is_a?(String) && entry_ref.match?(AuthAdmissionBinding::REFERENCE_PATTERN) &&
      BaseAuthAdmissionCoordinator::CLIENT_BINDING_PROOF_PARAMS.none? { |key| params.key?(key) }
  rescue ArgumentError
    false
  end

  def entry_ref = params.expect(:entry_ref)

  def attach_browser_session!(binding)
    model = admission_session_model
    raw_sid = nil
    admission_binding_model.connection_owner.connected_to(role: :writing) do
      admission_binding_model.transaction do
        locked = admission_binding_model.lock.find(binding.id)
        decision_time = admission_binding_model.database_now
        raise AuthAdmissionBinding::InvalidTransition unless locked.live?(now: decision_time)
        raise AuthAdmissionBinding::InvalidTransition unless locked.issued?
        raise AuthAdmissionBinding::InvalidTransition unless locked.curfew_at > decision_time

        auth_session, raw_sid = model.issue!(expires_at: locked.curfew_at, now: decision_time)
        locked.attach_auth_session!(auth_session:, confirmation_ref: SecureRandom.uuid)
      end
    end
    write_auth_ceremony_sid_cookie!(raw_sid, expires_at: binding.curfew_at)
    redirect_to_visa_confirmation!(binding.reload)
  end

  def redirect_to_visa_confirmation!(binding)
    uri = URI.join(visa_origin, "/ceremony/#{binding.confirmation_ref}/confirmation")
    redirect_to(uri.to_s, status: :see_other, allow_other_host: true)
  end

  def visa_origin
    OidcIssuer.for_resource_type(self.class::ADMISSION_RESOURCE_TYPE)
  end

  def current_session_matches_attached_binding?(binding)
    raw_sid = read_auth_ceremony_sid_cookie
    return false if raw_sid.blank?

    session_record = admission_session_model.find_active_by_raw_sid(raw_sid)
    session_record&.id == binding.auth_ceremony_session_id
  end

  def current_session_is_admitted_binding?(binding)
    raw_sid = read_auth_ceremony_sid_cookie
    return false if raw_sid.blank?

    session_record = admission_session_model.find_active_by_raw_sid(raw_sid)
    session_record&.id == binding.admitted_auth_ceremony_session_id && session_record&.admitted?
  end

  def redeem_admission!(binding)
    return redeem_step_up_admission!(binding) if step_up_admission?

    raw_sid, attached, transaction, intent = prepare_admission_redemption(binding)
    admitted, admitted_sid = commit_admission_redemption(binding, transaction, raw_sid, attached)
    reset_session
    session[SESSION_KEY] = binding.entry_ref
    write_auth_ceremony_sid_cookie!(admitted_sid, expires_at: admitted.expires_at)
    redirect_to(admission_selection_path(intent), status: :see_other)
  end

  def prepare_admission_redemption(binding)
    raw_sid = read_auth_ceremony_sid_cookie
    attached = admission_session_model.find_active_by_raw_sid(raw_sid)
    payload = BaseAuthAdmissionCoordinator.consume_entry_reference!(
      reference: binding.entry_ref,
      surface: admission_surface,
      expected_intent: binding.entry_intent,
      binding:,
      raw_auth_sid: raw_sid,
    )
    transaction = OidcAuthorizationTransactionCoordinator.find_by_transaction_id!(
      surface: admission_surface, transaction_id: payload.fetch("subject_ref"),
    )
    intent = AuthEntryIntentResolver.call(prompt: transaction.oidc_prompt, entry_intent: binding.entry_intent)
    validate_admission_intent!(intent)
    [raw_sid, attached, transaction, intent]
  end

  def commit_admission_redemption(binding, transaction, raw_sid, attached)
    admitted, admitted_sid = nil
    admission_binding_model.transaction do
      locked_transaction = transaction.class.lock.find(transaction.id)
      locked = admission_binding_model.lock.find(binding.id)
      locked_attached = admission_session_model.lock.find(attached.id)
      now = admission_binding_model.database_now
      unless locked.authorization_transaction_id == locked_transaction.id && locked.confirmed? &&
          locked.purpose == ADMISSION_PURPOSE && locked.curfew_at > now &&
          locked_transaction.pending? && !locked_transaction.expired?(now:) &&
          !locked_transaction.login_challenge_expired?(now:)
        raise AuthAdmissionBinding::InvalidTransition, "authentication admission is expired or unavailable"
      end

      intent = AuthEntryIntentResolver.call(
        prompt: locked_transaction.oidc_prompt, entry_intent: locked.entry_intent,
      )
      validate_admission_intent!(intent)
      admitted, admitted_sid = admission_session_model.rotate_and_admit!(
        admission_purpose: ADMISSION_PURPOSE,
        previous_raw_sid: raw_sid,
        authorization_transaction_ref: locked_transaction.transaction_id,
        expires_at: [locked.curfew_at, now + AuthCeremonySession::DEFAULT_TTL].min,
      )
      locked.redeem!(auth_session: locked_attached, admitted_auth_session: admitted)
    end
    [admitted, admitted_sid]
  end

  def validate_admission_intent!(intent)
    return if intent == "sign_in" || (admission_surface == "app" && intent == "sign_up")

    raise BaseAuthAdmissionCoordinator::Denied.new(
      "unsupported Base credential intent",
      code: "invalid_admission",
    )
  end

  def redeem_step_up_admission!(binding)
    raw_sid = read_auth_ceremony_sid_cookie
    payload = BaseAuthAdmissionCoordinator.consume_entry_reference!(
      reference: binding.entry_ref, surface: admission_surface, expected_intent: "step_up", binding:,
      raw_auth_sid: raw_sid,
    )
    transaction = BaseAuthAdmissionCoordinator.resolve_step_up_admission!(
      payload:, surface: admission_surface, expected_intent: "step_up",
    )
    admitted, admitted_sid =
      BaseAuthAdmissionCoordinator.with_admission_binding_lock!(binding) do |locked, parent|
        raise AuthAdmissionBinding::InvalidTransition unless parent.id == transaction.id

        attached = admission_session_model.find_active_by_raw_sid(raw_sid)
        now = admission_session_model.database_now
        next_session, next_sid = admission_session_model.rotate_and_admit!(
          admission_purpose: "step_up_handoff",
          previous_raw_sid: raw_sid,
          step_up_ceremony_transaction_ref: transaction.transaction_id,
          expires_at: [parent.expires_at, locked.curfew_at, now + AuthCeremonySession::DEFAULT_TTL].min,
        )
        locked.redeem!(auth_session: attached, admitted_auth_session: next_session)
        [next_session, next_sid]
      end
    reset_session
    write_auth_ceremony_sid_cookie!(admitted_sid, expires_at: admitted.expires_at)
    redirect_to(admission_step_up_path, status: :see_other)
  end

  def resume_admission_page!(binding)
    return redirect_to(admission_step_up_path, status: :see_other) if step_up_admission?

    BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
      binding:, ceremony_session_id: binding.admitted_auth_ceremony_session_id,
    ) do |locked_binding, transaction, _ceremony, _now|
      session[SESSION_KEY] = locked_binding.entry_ref
      intent = AuthEntryIntentResolver.call(prompt: transaction.oidc_prompt, entry_intent: locked_binding.entry_intent)
      redirect_to(admission_selection_path(intent), status: :see_other)
    end
  end

  def admission_selection_path(intent)
    return admission_sign_in_path if intent == "sign_in"
    return auth_app_sign_up_path if admission_surface == "app" && intent == "sign_up"

    raise ArgumentError, "unsupported credential intent"
  end

  def render_invalid
    render plain: "認証要求を確認できません。ログインを最初からやり直してください",
           status: :bad_request
  end

  def render_expired_admission_page(_binding)
    render_invalid
  end

  def render_expired_admission_on_error
    false
  end

  def admission_surface = self.class::ADMISSION_SURFACE

  def admission_session_model = BaseAuthAdmissionCoordinator.ceremony_session_class(admission_surface)

  def admission_binding_model = BaseAuthAdmissionCoordinator.admission_binding_model(admission_surface)

  def render_admission_unavailable
    render plain: "認証サービスを利用できません。ログインを最初からやり直してください",
           status: :service_unavailable
  end
end
