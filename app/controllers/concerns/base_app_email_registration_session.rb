# typed: false
# frozen_string_literal: true

# Requires the Rails session, Auth SID cookie reader, AppSignInEndedResponse, and
# AuthAdmissionCurfewGate helpers. The including controller owns callbacks and response selection.
module BaseAppEmailRegistrationSession
  extend ActiveSupport::Concern
  include ::AppSignInEndedResponse
  include ::AuthAdmissionCurfewGate

  SESSION_KEY = "base_app_email_registration"

  private

  def bound_auth_session(state)
    return unless state.is_a?(Hash)

    auth_session = registration_auth_session
    auth_session if auth_session&.sid_digest == state["sid_digest"]
  end

  def registration_auth_session
    reference = session[BaseFapiAuthAdmission::SESSION_KEY]
    return unless reference.is_a?(String) && AuthAdmissionBinding::REFERENCE_PATTERN.match?(reference)

    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference:)
    return unless binding.purpose == "authentication_handoff" && binding.redeemed?

    @admission_binding = binding

    with_live_authentication_admission!(binding) do |_locked_binding, _transaction, ceremony, _now|
      raw_sid = read_auth_ceremony_sid_cookie
      return if raw_sid.blank?

      auth_session = ClientAuthCeremonySession.find_active_by_raw_sid(raw_sid)
      return unless auth_session&.admitted? && auth_session.id == ceremony.id &&
        auth_session.authorization_transaction_ref == binding.authorization_transaction.transaction_id

      ceremony
    end
  end
end
