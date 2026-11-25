# typed: false
# frozen_string_literal: true

class TelephoneSignUpOtpDeliveryGuard
  def self.call(binding:, destination:, code:)
    OpBaseAppRecord.connected_to(role: :writing) do
      ClientTelephoneCeremonyTransaction.transaction do
        transaction = ClientTelephoneCeremonyTransaction.find_by(transaction_id: binding.transaction_ref)
        next false unless transaction

        ceremony = ClientAuthCeremonySession.lock.find_by(sid_digest: transaction.session_ref)
        next false unless ceremony&.admitted? && ceremony.active? &&
          ceremony.admission_purpose == "authentication_handoff"

        transaction.lock!
        digest = IdentifierBlindIndex.bidx_for_telephone(destination, realm: "app")
        next false unless digest && current_binding?(transaction, ceremony, binding, digest)

        transaction.deliver_telephone_otp!(generation: binding.generation, code:) { yield }
      end
    end
  end
  public_class_method :call

  def self.current_binding?(transaction, ceremony, binding, digest)
    binding.surface == "app" && transaction.surface == "app" &&
      transaction.purpose == "sign_up" && transaction.operation == "sign_up" &&
      transaction.session_ref == ceremony.sid_digest &&
      transaction.actor_ref == ceremony.authorization_transaction_ref &&
      transaction.telephone_candidate_ref == binding.flow_ref && transaction.normalized_number_digest == digest
  end
  private_class_method :current_binding?
end
