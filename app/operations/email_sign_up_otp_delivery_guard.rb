# typed: false
# frozen_string_literal: true

# Authorizes SES delivery only for the current Access-owned signup ceremony and OTP generation.
class EmailSignUpOtpDeliveryGuard
  def self.call(binding:, destination:, code:)
    raise ArgumentError, "Email signup delivery requires a transport block" unless block_given?

    OpBaseAppRecord.connected_to(role: :writing) do
      ClientEmailCeremonyTransaction.transaction do
        transaction = ClientEmailCeremonyTransaction.find_by(transaction_id: binding.sign_up_email_transaction_ref)
        next refuse("transaction_missing") unless transaction

        ceremony = ClientAuthCeremonySession.lock.find_by(sid_digest: transaction.session_ref)
        next refuse("ceremony_unavailable") unless ceremony&.admitted? && ceremony.active? &&
          ceremony.admission_purpose == "authentication_handoff"

        transaction.lock!
        destination_digest = IdentifierBlindIndex.bidx_for_email(destination, realm: "app")
        next refuse("binding_mismatch") unless current_binding?(transaction, ceremony, binding, destination_digest)

        delivered = transaction.deliver_email_otp!(generation: binding.sign_up_email_otp_generation, code:) { yield }
        delivered || refuse("challenge_unavailable")
      end
    end
  end
  public_class_method :call

  def self.refuse(reason)
    Rails.logger.info(JitLogEvent.format("email.signup_otp_delivery_refused", reason:))
    false
  end
  private_class_method :refuse

  def self.current_binding?(transaction, ceremony, binding, destination_digest)
    transaction.purpose == "sign_up" && transaction.operation == "sign_up" &&
      transaction.surface == "app" && transaction.session_ref == ceremony.sid_digest &&
      transaction.actor_ref == ceremony.authorization_transaction_ref &&
      transaction.email_candidate_ref == binding.sign_up_flow_ref &&
      transaction.normalized_email_digest.present? && transaction.normalized_email_digest == destination_digest
  end
  private_class_method :current_binding?
end
