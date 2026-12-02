# frozen_string_literal: true

require "test_helper"

class EmailSignUpOtpDeliveryGuardTest < ActiveSupport::TestCase
  test "allows only the current signup challenge and its matching destination" do
    destination = "signup@example.test"
    ceremony, = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: SecureRandom.uuid,
    )
    transaction = ClientEmailCeremonyTransaction.create!(
      transaction_id: SecureRandom.uuid, grant_jti: SecureRandom.uuid, surface: "app",
      actor_ref: ceremony.authorization_transaction_ref, session_ref: ceremony.sid_digest,
      email_candidate_ref: "signup-fixture", operation: "sign_up", expires_at: ceremony.expires_at,
      normalized_email_digest: IdentifierBlindIndex.bidx_for_email(destination, realm: "app"),
    )
    code = transaction.issue_email_otp!(purpose: "sign_up")
    binding = EmailSignUpOtpDeliveryBindingValue.for(
      purpose: "sign_up", sign_up_flow_ref: transaction.email_candidate_ref,
      sign_up_email_transaction_ref: transaction.transaction_id,
      sign_up_email_otp_generation: transaction.otp_generation,
    )
    delivered = 0

    assert EmailSignUpOtpDeliveryGuard.call(binding:, destination:, code:) { delivered += 1 }
    messages = []
    Rails.logger.stub(:info, ->(message) { messages << message }) do
      assert_not EmailSignUpOtpDeliveryGuard.call(binding:, destination: "other@example.test", code:) { delivered += 1 }
      transaction.update_column(:otp_issued_at, 31.seconds.ago)
      transaction.reissue_email_otp!

      assert_not EmailSignUpOtpDeliveryGuard.call(binding:, destination:, code:) { delivered += 1 }
    end
    assert_equal 1, delivered
    assert_equal(
      [
        { "event" => "email.signup_otp_delivery_refused", "data" => { "reason" => "binding_mismatch" } },
        { "event" => "auth.email_otp.delivery_suppressed", "data" => { "reason" => "challenge_not_deliverable" } },
        { "event" => "email.signup_otp_delivery_refused", "data" => { "reason" => "challenge_unavailable" } },
      ],
      messages.map { |message| JSON.parse(message) },
    )
  end
end
