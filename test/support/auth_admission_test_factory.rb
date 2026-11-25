# frozen_string_literal: true

# Builds the same redeemed Auth APP admission used by browser-facing authentication operations.
module AuthAdmissionTestFactory
  module_function

  def admit!(intent: "sign_in")
    nonce = SecureRandom.urlsafe_base64(32)
    issuance = OidcTestEntry.issue!(surface: "app", intent:, base_browser_nonce: nonce, base_token: nil)
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: issuance.reference)
    attached, raw_sid = ClientAuthCeremonySession.issue!(expires_at: binding.curfew_at)
    binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(surface: "app", entry_ref: binding.entry_ref, nonce:),
    )
    BaseAuthAdmissionCoordinator.consume_entry_reference!(
      reference: issuance.reference, surface: "app", expected_intent: intent, binding:, raw_auth_sid: raw_sid,
    )
    admitted, admitted_sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
      authorization_transaction_ref: issuance.transaction.transaction_id, expires_at: binding.curfew_at,
    )
    binding.redeem!(auth_session: attached, admitted_auth_session: admitted)
    binding =
      OpBaseAppRecord.connected_to(role: :writing) do
        ClientAuthAdmissionBinding.includes(:authorization_transaction).find(binding.id)
      end

    [binding, admitted.reload, issuance.transaction, admitted_sid]
  end
end
