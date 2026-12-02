# typed: false
# frozen_string_literal: true

module AuthAppSignFlowBinding
  extend ActiveSupport::Concern

  LOCATOR_KEY = "auth_app_sign_flow_locator"
  SIGN_UP_PHASE_STATUSES = {
    "social_callback" => ClientSignUpFlowStatus::SOCIAL_CALLBACK_PENDING,
    "contact" => ClientSignUpFlowStatus::CONTACT_PENDING,
    "contact_verified" => ClientSignUpFlowStatus::CONTACT_VERIFIED,
    "guardrail" => ClientSignUpFlowStatus::GUARDRAIL_PENDING,
  }.freeze
  private_constant :SIGN_UP_PHASE_STATUSES

  private

  # Called inside the admission transaction after the owning flow is ready to complete.
  def authentication_completion_path(ceremony, method:, subject_ref:, authentication_epoch:, session_key: nil)
    ceremony.record_authentication_evidence!(method:, subject_ref:, authentication_epoch:)
    session.delete(LOCATOR_KEY)
    session.delete(session_key) if session_key
    session.delete(BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY)
    auth_app_sign_oidc_handoff_path
  end

  def sign_flow_query(flow)
    { fb: SignFlowBindingCodec.encode(flow) }
  end

  def sign_flow_binding
    SignFlowBindingCodec.decode(request.query_parameters["fb"])
  end

  def sign_flow_locator_matches?(flow)
    nonce = session[LOCATOR_KEY]
    nonce.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(
      flow.nonce_digest, Digest::SHA256.hexdigest(nonce),
    )
  end

  def sign_flow_read?
    request.get? || request.head?
  end

  def start_sign_in_method!(binding, ceremony, now, method:, phase:)
    nonce = SecureRandom.urlsafe_base64(32)
    flow = binding.claim_sign_in_method!(
      method:, phase:, nonce_digest: Digest::SHA256.hexdigest(nonce),
      now:, expires_at: [binding.curfew_at, ceremony.expires_at].min,
      registration_reference: session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY],
    )
    session[LOCATOR_KEY] = nonce
    flow
  rescue ClientAuthAdmissionBinding::SignMethodAlreadyStarted
    raise BaseAuthAdmissionCoordinator::Denied.new("authentication already started", code: "method_started")
  end

  def sign_in_flow_gate(binding, now, method:, phase:, read_only: false, halt_on_mismatch: !read_only)
    envelope = sign_flow_binding
    return unless envelope&.kind == "sign_in"

    scope = binding.sign_in_flows
    scope = scope.lock unless read_only
    flow = scope.find_by(public_id: envelope.flow_public_id)
    return unless flow&.auth_phase_open?(now) && sign_flow_locator_matches?(flow)
    return unless envelope.expires_at == flow.expires_at.to_i

    return flow if flow.sign_in_primary_pending? && flow.entry_method == method &&
      SignFlowBindingCodec.current?(envelope, flow, phase:)

    if halt_on_mismatch
      flow.halt_sign_in!
      session.delete(LOCATOR_KEY)
      session.delete(Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY)
    end
    nil
  end

  def sign_up_flow_gate(admission, now, method:, phase:, read_only: sign_flow_read?, halt_on_mismatch: !read_only)
    envelope = sign_flow_binding
    return unless envelope&.kind == "sign_up"

    scope = admission.sign_up_flows
    scope = scope.lock unless read_only
    flow = scope.find_by(public_id: envelope.flow_public_id)
    return unless flow&.sign_up_in_progress? && flow.cycle_accessible?(now) && flow.expires_at > now
    return unless sign_flow_locator_matches?(flow) && envelope.expires_at == flow.expires_at.to_i

    if flow.status_id == SIGN_UP_PHASE_STATUSES.fetch(phase) && flow.entry_method == method &&
        SignFlowBindingCodec.current?(envelope, flow, phase:)
      @sign_up_step_query = sign_flow_query(flow)
      return flow
    end

    if halt_on_mismatch
      flow.halt_sign_up!
      session.delete(LOCATOR_KEY)
      session.delete(BaseAppEmailRegistrationSession::SESSION_KEY)
    end
    nil
  end

  def with_registration_step(method:, phase:, halt_on_mismatch: true)
    if sign_flow_read?
      flow = sign_up_flow_gate(@admission_binding, ClientSignUpFlow.database_now, method:, phase:)
      return render_app_sign_in_ended unless flow

      return yield flow
    end

    with_live_authentication_admission!(@admission_binding) do |binding, _transaction, ceremony, now|
      flow = sign_up_flow_gate(binding, now, method:, phase:, halt_on_mismatch:)
      next render_app_sign_in_ended unless flow

      yield flow, ceremony
    end
  end
end
