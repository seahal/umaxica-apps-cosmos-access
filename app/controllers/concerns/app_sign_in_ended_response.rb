# frozen_string_literal: true

module AppSignInEndedResponse
  extend ActiveSupport::Concern
  include ::AuthCeremonySidCookie

  # Requires the Rails session, request, response, translation helpers, and the Auth admission
  # coordinator. The caller opts into these response methods explicitly; inclusion installs no
  # callbacks or session changes.

  private

  def render_app_sign_in_ended
    return if render_app_sign_in_expiry_refusal

    apply_app_sign_in_ended_headers
    render plain: t("sign.app.authentication.operation_unavailable"), status: :gone
  end

  # Restarting needs a new authorization request from the relying party, so the copy sends the user
  # back to that service instead of suggesting a reload.
  def render_app_sign_in_expired
    apply_app_sign_in_ended_headers
    render plain: t("sign.app.authentication.sign_in_expired"), status: :gone
  end

  def render_app_sign_in_expired_if_owned
    binding = expired_app_sign_in_binding
    return false unless binding

    raw_sid = read_auth_ceremony_sid_cookie
    return false if raw_sid.present? && !admitted_auth_session_cookie_matches?(binding, raw_sid)

    render_app_sign_in_expired
    true
  rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError
    false
  end

  def render_app_sign_in_expiry_refusal
    binding = expired_app_sign_in_binding
    return false unless binding
    return true if render_app_sign_in_expired_if_owned

    apply_app_sign_in_ended_headers
    render plain: t("sign.app.authentication.operation_unavailable"), status: :unprocessable_content
    true
  end

  def expired_app_sign_in_binding
    reference = session[BaseFapiAuthAdmission::SESSION_KEY]
    return unless reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)

    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference:)
    return unless binding.is_a?(ClientAuthAdmissionBinding)
    return unless binding.purpose == "authentication_handoff" && binding.redeemed?
    return if AdmissionCurfewValue.for(binding).within?

    binding
  rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError
    nil
  end

  def admitted_auth_session_cookie_matches?(binding, raw_sid)
    ceremony = ClientAuthCeremonySession.find_by(id: binding.admitted_auth_ceremony_session_id)
    return false unless ceremony&.admitted? && ceremony.admission_purpose == "authentication_handoff" &&
      ceremony.authorization_transaction_ref == binding.authorization_transaction.transaction_id

    actual_digest = ClientAuthCeremonySession.digest_for(ClientAuthCeremonySession.decode_sid(raw_sid))
    ActiveSupport::SecurityUtils.secure_compare(ceremony.sid_digest, actual_digest)
  end

  def apply_app_sign_in_ended_headers
    request.session_options[:skip] = true
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    request.content_security_policy = request.content_security_policy.clone.tap { |policy| policy.script_src(:none) }
  end
end
