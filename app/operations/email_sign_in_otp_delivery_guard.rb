# typed: false
# frozen_string_literal: true

class EmailSignInOtpDeliveryGuard
  def self.call(binding:, destination:, code:)
    OpBaseAppRecord.connected_to(role: :writing) do
      ClientEmailCeremonyTransaction.transaction do
        ceremony = ClientAuthCeremonySession.lock.find_by(id: binding.auth_ceremony_session_ref)
        next false unless ceremony&.admitted? && ceremony.active? &&
          ceremony.admission_purpose == "authentication_handoff"

        transaction = ClientEmailCeremonyTransaction.lock.find_by(
          surface: "app", operation: "sign_in", purpose: "sign_in", session_ref: ceremony.sid_digest,
          actor_ref: ceremony.authorization_transaction_ref, otp_generation: binding.auth_email_otp_generation,
        )
        digest = IdentifierBlindIndex.bidx_for_email(destination, realm: "app")
        next false unless transaction && digest && digest == transaction.normalized_email_digest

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
end
