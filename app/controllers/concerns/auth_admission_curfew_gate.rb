# typed: false
# frozen_string_literal: true

# Controller helper methods depend on a trusted AuthAdmissionBinding argument. They require no
# methods from the including controller.
module AuthAdmissionCurfewGate
  private

  def enforce_admission_curfew!(binding)
    return if AdmissionCurfewValue.for(binding).within?

    Rails.logger.info(JitLogEvent.format("auth.admission_refused", reason: "curfew_passed"))
    raise BaseAuthAdmissionCoordinator::Denied.new("sign-in path curfew has passed", code: "expired_admission")
  end

  def with_live_authentication_admission!(binding, ceremony_session_id: binding.admitted_auth_ceremony_session_id, &)
    BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
      binding:, ceremony_session_id:, &
    )
  end

  def require_live_authentication_admission!(binding)
    with_live_authentication_admission!(binding) { true }
  end
end
