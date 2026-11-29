# frozen_string_literal: true

class FirstEmailEnrollmentChallenge
  class Unavailable < StandardError; end

  class RetryLater < StandardError; end

  class << self
    public

    def issue!(actor_ref:, ceremony:, reference:, email:, expires_at:)
      digest = IdentifierBlindIndex.bidx_for_email(email, realm: "app")
      transaction, code =
        OpBaseAppRecord.connected_to(role: :writing) do
          OpBaseAppRecord.transaction do
            current = ClientEmailCeremonyTransaction.lock.find_by(grant_jti: grant_id(reference))
            if current
              reissue(current, actor_ref:, ceremony:, digest:)
            else
              transaction = ClientEmailCeremonyTransaction.create_transaction!(
                surface: "app", actor_ref:, session_ref: ceremony, operation: "registration",
                grant_jti: grant_id(reference), transaction_id: SecureRandom.uuid,
                email_candidate_ref: PublicId.generate, normalized_email_digest: digest, expires_at:,
              )
              [transaction, transaction.issue_email_otp!(purpose: "credential_registration")]
            end
          end
        end

      job = Email::App::OtpMailer.with(
        purpose: "credential_registration", first_email_enrollment: true,
        email_address: email, public_id: transaction.email_candidate_ref,
        contact_ceremony_transaction_ref: transaction.transaction_id,
        contact_otp_generation: transaction.otp_generation,
        encrypted_hotp_token: OutboundSensitivePayload.encrypt_email_otp(code),
      ).create.deliver_later
      raise Unavailable unless job && !job.enqueue_error

      transaction.transaction_id
    rescue ActiveRecord::RecordInvalid => e
      raise unless e.record.errors.of_kind?(:grant_jti, :taken)

      raise RetryLater
    rescue ActiveRecord::RecordNotUnique => e
      index = e.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME) if e.cause.is_a?(PG::UniqueViolation)
      raise unless index == "index_client_email_ceremony_transactions_on_grant_jti"

      raise RetryLater
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      raise Unavailable, "Email enrollment delivery unavailable", cause: nil
    end

    def verified?(state:, code:)
      OpBaseAppRecord.connected_to(role: :writing) do
        transaction = ClientEmailCeremonyTransaction.find_by(
          transaction_id: state.fetch("transaction"), grant_jti: grant_id(state.fetch("reference")),
          actor_ref: state.fetch("subject"), session_ref: state.fetch("ceremony"), operation: "registration",
          normalized_email_digest: IdentifierBlindIndex.bidx_for_email(state.fetch("email"), realm: "app"),
        )
        return false unless transaction

        binding = {
          purpose: "credential_registration",
          actor_ref: transaction.actor_ref,
          session_ref: transaction.session_ref,
          operation: "registration",
          candidate_ref: transaction.email_candidate_ref,
          code:,
        }
        # A lost Base response can be retried only with the already-proven code and live receipt.
        return true if transaction.email_otp_verified_evidence?(**binding)

        transaction.verify_email_otp!(**binding) do |valid|
          ClientOtpVerificationFailureBudget.new.verify!(
            purpose: :credential_registration, channel: :email, destination_digest: transaction.normalized_email_digest,
            valid:,
          ) == :verified
        end
      end
    end

    def deliver(binding:, destination:, code:, &)
      OpBaseAppRecord.connected_to(role: :writing) do
        transaction = ClientEmailCeremonyTransaction.find_by(
          transaction_id: binding.contact_ceremony_transaction_ref, surface: "app", operation: "registration",
          purpose: "credential_registration",
          normalized_email_digest: IdentifierBlindIndex.bidx_for_email(destination, realm: "app"),
        )
        return false unless transaction&.grant_jti&.start_with?("first-email:")

        transaction.deliver_email_otp!(generation: binding.contact_otp_generation, code:, &)
      end
    end

    private

    def reissue(current, actor_ref:, ceremony:, digest:)
      unless current.actor_ref == actor_ref && current.session_ref == ceremony &&
          current.normalized_email_digest == digest && current.operation == "registration"
        raise Unavailable
      end

      now = OpBaseAppRecord.database_now
      raise RetryLater if current.updated_at > ContactOtpTimingValue::SEND_COOLDOWN.ago(now)
      raise Unavailable unless current.email_otp_deliverable?(generation: current.otp_generation, at: now)

      [current, current.reissue_email_otp!]
    end

    def grant_id(reference) = "first-email:#{Digest::SHA256.hexdigest(reference)}"
  end
end
