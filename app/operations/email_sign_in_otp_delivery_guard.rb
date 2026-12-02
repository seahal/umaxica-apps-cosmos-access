# typed: false
# frozen_string_literal: true

class EmailSignInOtpDeliveryGuard
  def self.call(binding:, destination:, code:)
    OpBaseAppRecord.connected_to(role: :writing) do
      ClientEmailCeremonyTransaction.transaction do
        ceremony = ClientAuthCeremonySession.lock.find_by(id: binding.auth_ceremony_session_ref)
        unless ceremony&.admitted? && ceremony.active? && ceremony.admission_purpose == "authentication_handoff"
          next log_suppression("admission_not_active")
        end

        transaction = ClientEmailCeremonyTransaction.lock.find_by(
          surface: "app", operation: "sign_in", purpose: "sign_in", session_ref: ceremony.sid_digest,
          actor_ref: ceremony.authorization_transaction_ref, otp_generation: binding.auth_email_otp_generation,
        )
        digest = IdentifierBlindIndex.bidx_for_email(destination, realm: "app")
        unless transaction && digest && digest == transaction.normalized_email_digest
          next log_suppression("challenge_binding_mismatch")
        end

        transaction.deliver_email_otp!(generation: binding.auth_email_otp_generation, code:) do
          lookup = ClientAuthApiClient.new.call(
            operation: "email_authentication_lookup", attributes: { email: destination },
          )
          unless lookup.verified?
            raise GovernanceLookupUnavailableError, "Governance Email OTP delivery authority is unavailable"
          end

          yield if lookup.claims["contact_ref"] == transaction.email_candidate_ref
        end
      end
    end
  end
  public_class_method :call

  private

  def self.log_suppression(reason)
    Rails.logger.info(JitLogEvent.format("auth.email_otp.delivery_suppressed", reason:))
    false
  end
  private_class_method :log_suppression
end
