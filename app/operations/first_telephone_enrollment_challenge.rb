# frozen_string_literal: true

class FirstTelephoneEnrollmentChallenge
  class Unavailable < StandardError; end

  class RetryLater < StandardError; end

  class << self
    public

    def issue!(actor_ref:, ceremony:, reference:, telephone:, expires_at:)
      digest = IdentifierBlindIndex.bidx_for_telephone(telephone, realm: "app")
      raise Unavailable unless digest

      transaction, code =
        OpBaseAppRecord.connected_to(role: :writing) do
          OpBaseAppRecord.transaction do
            current = ClientTelephoneCeremonyTransaction.lock.find_by(grant_jti: grant_id(reference))
            if current
              reissue(current, actor_ref:, ceremony:, digest:)
            else
              created = ClientTelephoneCeremonyTransaction.create_transaction!(
                surface: "app", actor_ref:, session_ref: ceremony, operation: "registration",
                grant_jti: grant_id(reference), transaction_id: SecureRandom.uuid,
                telephone_candidate_ref: PublicId.generate, normalized_number_digest: digest, expires_at:,
              )
              [created, created.issue_telephone_otp!(purpose: "credential_registration")]
            end
          end
        end

      record = Data.define(:number).new(telephone)
      OtpTelephoneAdapter.new(surface: "app").deliver(
        record:, otp_code: code, purpose: "credential_registration",
        public_id: transaction.telephone_candidate_ref,
        contact_ceremony_transaction_ref: transaction.transaction_id,
        contact_otp_generation: transaction.otp_generation,
      )
      transaction.transaction_id
    rescue ActiveRecord::RecordInvalid => e
      raise unless e.record.errors.of_kind?(:grant_jti, :taken)

      raise RetryLater
    rescue ActiveRecord::RecordNotUnique => e
      index = e.cause.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME) if e.cause.is_a?(PG::UniqueViolation)
      raise unless index == "index_client_telephone_ceremony_transactions_on_grant_jti"

      raise RetryLater
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      raise Unavailable, "Telephone enrollment delivery unavailable", cause: nil
    end

    def verified?(state:, code:)
      OpBaseAppRecord.connected_to(role: :writing) do
        transaction = ClientTelephoneCeremonyTransaction.find_by(
          transaction_id: state.fetch("transaction"), grant_jti: grant_id(state.fetch("reference")),
          actor_ref: state.fetch("subject"), session_ref: state.fetch("ceremony"), operation: "registration",
          normalized_number_digest: IdentifierBlindIndex.bidx_for_telephone(state.fetch("telephone"), realm: "app"),
        )
        return false unless transaction

        binding = {
          purpose: "credential_registration",
          actor_ref: transaction.actor_ref,
          session_ref: transaction.session_ref,
          operation: "registration",
          candidate_ref: transaction.telephone_candidate_ref,
          code:,
        }
        return true if transaction.telephone_otp_verified_evidence?(**binding)

        transaction.verify_telephone_otp!(**binding) do |valid|
          ClientOtpVerificationFailureBudget.new.verify!(
            purpose: :credential_registration, channel: :telephone,
            destination_digest: transaction.normalized_number_digest, valid:,
          ) == :verified
        end
      end
    end

    def deliver(binding:, destination:, code:, &)
      OpBaseAppRecord.connected_to(role: :writing) do
        transaction = ClientTelephoneCeremonyTransaction.find_by(
          transaction_id: binding.transaction_ref, surface: "app", operation: "registration",
          purpose: "credential_registration",
          normalized_number_digest: IdentifierBlindIndex.bidx_for_telephone(destination, realm: "app"),
        )
        return false unless transaction&.grant_jti&.start_with?("settings-telephone:")
        return false unless transaction.telephone_candidate_ref == binding.candidate_ref

        transaction.deliver_telephone_otp!(generation: binding.generation, code:, &)
      end
    end

    private

    def reissue(current, actor_ref:, ceremony:, digest:)
      unless current.actor_ref == actor_ref && current.session_ref == ceremony &&
          current.normalized_number_digest == digest && current.operation == "registration"
        raise Unavailable
      end

      now = OpBaseAppRecord.database_now
      raise Unavailable unless current.telephone_otp_deliverable?(generation: current.otp_generation, at: now)

      [current, current.reissue_telephone_otp!]
    end

    def grant_id(reference) = "settings-telephone:#{Digest::SHA256.hexdigest(reference)}"
  end
end
