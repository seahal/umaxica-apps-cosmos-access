# frozen_string_literal: true

require "test_helper"

class TelephoneSignUpOtpDeliveryGuardTest < ActiveSupport::TestCase
  test "only the current telephone signup generation can be sent to the bound destination" do
    destination = "+819012345678"
    ceremony, = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: SecureRandom.uuid,
    )
    transaction = ClientTelephoneCeremonyTransaction.create!(
      transaction_id: SecureRandom.uuid, grant_jti: SecureRandom.uuid, surface: "app",
      actor_ref: ceremony.authorization_transaction_ref, session_ref: ceremony.sid_digest,
      telephone_candidate_ref: PublicId.generate, operation: "sign_up", expires_at: ceremony.expires_at,
      normalized_number_digest: IdentifierBlindIndex.bidx_for_telephone(destination, realm: "app"),
    )
    code = transaction.issue_telephone_otp!(purpose: "sign_up")
    binding = TelephoneSignUpOtpDeliveryBindingValue.for_sms(
      otp_binding: ["app", "sign_up", transaction.telephone_candidate_ref,
                    transaction.transaction_id, transaction.otp_generation,],
    )
    delivered = 0

    assert TelephoneSignUpOtpDeliveryGuard.call(binding:, destination:, code:) { delivered += 1 }
    assert_not TelephoneSignUpOtpDeliveryGuard.call(binding:, destination: "+819098765432", code:) { delivered += 1 }

    transaction.update_column(:otp_issued_at, 31.seconds.ago)
    transaction.reissue_telephone_otp!

    assert_not TelephoneSignUpOtpDeliveryGuard.call(binding:, destination:, code:) { delivered += 1 }
    assert_equal 1, delivered
  end
end
