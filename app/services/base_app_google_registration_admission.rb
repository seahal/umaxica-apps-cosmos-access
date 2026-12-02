# typed: false
# frozen_string_literal: true

# Resolve the same redeemed Auth admission on both sides of the provider navigation.
class BaseAppGoogleRegistrationAdmission
  CONTEXT_KEY = "base_app_google_registration_oauth"

  def self.resolve!(entry_ref:, raw_sid:, intent: "signup", registration_sign_in_ref: nil)
    unless entry_ref.is_a?(String) && entry_ref.match?(AuthAdmissionBinding::REFERENCE_PATTERN)
      raise BaseAuthAdmissionCoordinator::Denied.new("missing Google registration admission", code: "invalid_admission")
    end

    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference: entry_ref)
    transaction = binding.authorization_transaction
    unless binding.redeemed? && binding.purpose == "authentication_handoff" &&
        binding.admitted_auth_ceremony_session_id.present?
      raise BaseAuthAdmissionCoordinator::Denied.new("invalid Google registration admission", code: "invalid_admission")
    end

    auth_session = ClientAuthCeremonySession.find_by(id: binding.admitted_auth_ceremony_session_id)
    unless AdmissionCurfewValue.for(binding).within?
      unless admitted_ceremony_matches_binding?(auth_session, binding, transaction) &&
          auth_sid_cookie_matches?(auth_session, raw_sid)
        raise BaseAuthAdmissionCoordinator::Denied.new(
          "expired Google registration admission is not browser-bound", code: "invalid_admission",
        )
      end

      raise BaseAuthAdmissionCoordinator::Denied.new(
        "Google registration admission curfew has passed", code: "expired_admission",
      )
    end

    auth_session = ClientAuthCeremonySession.find_active_by_raw_sid(raw_sid)
    unless admitted_ceremony_matches_binding?(auth_session, binding, transaction)
      raise BaseAuthAdmissionCoordinator::Denied.new("invalid Google registration admission", code: "invalid_admission")
    end

    target = { "signup" => "sign_up", "login" => "sign_in" }.fetch(intent)
    unless AuthEntryIntentResolver.allows?(binding, target:, registration_sign_in_ref:)
      raise BaseAuthAdmissionCoordinator::Denied.new("registration intent mismatch", code: "invalid_admission")
    end
    if binding.sign_method_started? &&
        !(target == "sign_in" && binding.registration_sign_in_entry?(registration_sign_in_ref))
      raise BaseAuthAdmissionCoordinator::Denied.new("different authentication started", code: "method_started")
    end

    auth_session
  end

  # The callback state is a one-time write, so consume it only after the parent, binding and
  # ceremony have been reloaded and the original curfew checked under their writer locks.
  def self.consume_callback_state!(admitted:, entry_ref:, state:, provider:, intent:)
    with_live_admission!(admitted:, entry_ref:) do
      SocialAuthCallbackStateStore.consume!(state:, provider:, intent:)
    end
  end

  # Use the same writer lock order as Visa's switch. Provider and Governance calls happen outside
  # these locks; callback state consumption and the final result write recheck the curfew inside.
  def self.with_live_admission!(admitted:, entry_ref:)
    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference: entry_ref)
    unless binding.purpose == "authentication_handoff" &&
        binding.admitted_auth_ceremony_session_id == admitted.id
      raise BaseAuthAdmissionCoordinator::Denied.new("social admission changed", code: "invalid_admission")
    end

    BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
      binding:, ceremony_session_id: admitted.id,
    ) do |locked_binding, _transaction, ceremony, now|
      unless ceremony.sid_digest == admitted.sid_digest
        raise BaseAuthAdmissionCoordinator::Denied.new("social ceremony changed", code: "invalid_admission")
      end

      yield locked_binding, ceremony, now
    end
  end

  # Revalidate the original child before accepting the verified provider result.
  def self.accept_callback!(admitted:, entry_ref:, intent:)
    with_live_admission!(admitted:, entry_ref:) do |binding, ceremony, now|
      case intent
      when "signup"
        if BaseAuthAdmissionCoordinator.switch_ceremony_progressed?(binding, ceremony)
          raise BaseAuthAdmissionCoordinator::Denied.new(
            "social registration already started",
            code: "invalid_admission",
          )
        end
      when "login"
        if binding.sign_in_flows.exists? || binding.sign_up_flows.where.not(
          status_id: ClientSignUpFlowStatus::COMPLETED,
        ).exists?
          raise BaseAuthAdmissionCoordinator::Denied.new("different authentication started", code: "method_started")
        end
      else
        raise BaseAuthAdmissionCoordinator::Denied.new("social callback intent is invalid", code: "invalid_admission")
      end

      yield ceremony, binding, now
    end
  end

  def self.context_for(auth_session, intent: "signup")
    {
      "intent" => intent,
      "sid_digest" => auth_session.sid_digest,
      "transaction_id" => auth_session.authorization_transaction_ref,
    }
  end

  def self.admitted_ceremony_matches_binding?(auth_session, binding, transaction)
    auth_session&.admitted? && auth_session.id == binding.admitted_auth_ceremony_session_id &&
      auth_session.admission_purpose == "authentication_handoff" &&
      auth_session.authorization_transaction_ref == transaction.transaction_id
  end
  private_class_method :admitted_ceremony_matches_binding?

  def self.auth_sid_cookie_matches?(auth_session, raw_sid)
    return true if raw_sid.blank?
    return false unless auth_session

    actual_digest = ClientAuthCeremonySession.digest_for(ClientAuthCeremonySession.decode_sid(raw_sid))
    ActiveSupport::SecurityUtils.secure_compare(auth_session.sid_digest, actual_digest)
  rescue ArgumentError
    false
  end
  private_class_method :auth_sid_cookie_matches?

  public_class_method :resolve!, :consume_callback_state!, :with_live_admission!, :accept_callback!, :context_for
end
