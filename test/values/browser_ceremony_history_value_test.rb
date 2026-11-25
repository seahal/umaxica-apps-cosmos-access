# frozen_string_literal: true

require "test_helper"

class BrowserCeremonyHistoryValueTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "Visa checks a persisted pending selection and refuses it after cancellation" do
    issuance = OidcTestEntry.issue!(
      surface: "app", intent: "sign_in", base_browser_nonce: SecureRandom.urlsafe_base64(32), base_token: nil,
    )
    transaction = issuance.transaction
    binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: "app", reference: issuance.reference)
    subject = "s" * 21
    transaction.register_authentication!(
      actor_ref: subject, session_ref: "a" * 21, auth_method: "passkey", acr: "aal2",
      authentication_event_at: ClientOidcAuthorizationTransaction.database_now,
    )
    transaction, generation = transaction.prepare_result_delivery!(result_digest: "d" * 64)
    resolution = ClientOidcSessionResolution.create!(
      transaction_id: transaction.id, admission_binding_id: binding.id, subject_public_id: subject,
      result_generation: generation, expires_at: ClientOidcSessionResolution.database_now + 1.minute, status: "pending",
    )

    fingerprint = BrowserCeremonyHistoryValue.visa(transaction:, binding:)

    assert_match(/\A[0-9a-f]{64}\z/, fingerprint)
    assert_equal fingerprint, BrowserCeremonyHistoryValue.visa(transaction:, binding:)
    resolution.update!(status: "cancelled")

    assert_nil BrowserCeremonyHistoryValue.visa(transaction:, binding:)
  end
end
