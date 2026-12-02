# frozen_string_literal: true

class BaseStepUpEmail
  class Refused < StandardError; end

  class Unavailable < StandardError; end

  class CoolingDown < StandardError; end

  class ResendLimitReached < StandardError; end

  class << self
    public

    def deliver(ceremony:, contact_ref:)
      code = SecureRandom.random_number(1_000_000).to_s.rjust(6, "0")
      record, generation = issue_code!(ceremony, contact_ref, code)
      result = ClientAuthApiClient.new.call(
        operation: "step_up_email_deliver",
        attributes: { sub: ceremony.actor_ref, contact_ref:, transaction_ref: ceremony.transaction_id, otp_code: code },
      )
      delivered = result.verified? && result.claims["result"] == "delivered"
      recorded = record.mark_bound_email_delivery!(transaction: ceremony, generation:, success: delivered)
      raise Unavailable if result.unavailable?

      delivered && recorded
    end

    def verify(ceremony:, code:)
      OpBaseAppRecord.connected_to(role: :writing) do
        record = ClientStepUpSession.find_by(step_up_ceremony_transaction_ref: ceremony.transaction_id)
        next false unless record

        ceremony.with_lock do
          record.with_lock do
            next false unless record.step_up_ceremony_transaction_ref == ceremony.transaction_id &&
              record.attempt_count < ContactOtpTimingValue::FAILURE_LIMIT

            verified = record.consume_bound_email_code!(
              transaction: ceremony, credential_ref: record.email_credential_ref, code:,
            )
            record.update!(attempt_count: record.attempt_count + 1) unless verified
            verified
          end
        end
      end
    end

    private

    def issue_code!(ceremony, contact_ref, code)
      OpBaseAppRecord.connected_to(role: :writing) do
        ceremony.with_lock do
          link = ClientOidcStepUpBinding.includes(:grant).find_by!(step_up_ceremony_transaction_id: ceremony.id)
          root = ClientToken.lock.find_by!(public_id: ceremony.session_ref)
          device = root.device_session_record
          now = ClientToken.database_now
          raise Refused unless root.public_id == ceremony.session_ref && root.subject_public_id == ceremony.actor_ref &&
            root.active_status?(now) && device&.usable? && device.current_refresh_token_id == root.id &&
            OpGrantRootBindingService.matches?(root:, device:, grant: link.grant)

          record = ClientStepUpSession.lock.find_or_initialize_by(user_token_id: root.id)
          same_ceremony = record.step_up_ceremony_transaction_ref == ceremony.transaction_id
          bind_record!(record, ceremony, now)
          raise Refused if record.attempt_count >= ContactOtpTimingValue::FAILURE_LIMIT
          raise CoolingDown if record.email_code_issued_at && record.email_code_issued_at > now - ContactOtpTimingValue::SEND_COOLDOWN

          if same_ceremony && record.email_code_issued_at
            raise ResendLimitReached if ceremony.otp_resend_count >= ContactOtpTimingValue::RESEND_LIMIT

            ceremony.update!(otp_resend_count: ceremony.otp_resend_count + 1)
          end

          generation = record.issue_bound_email_code!(transaction: ceremony, credential_ref: contact_ref, code:)
          [record, generation]
        end
      end
    end

    def bind_record!(record, ceremony, now)
      return if record.step_up_ceremony_transaction_ref == ceremony.transaction_id

      if record.persisted? && record.discard_at > now
        previous = ClientStepUpCeremonyTransaction.find_by(transaction_id: record.step_up_ceremony_transaction_ref)
        raise Refused unless previous && (previous.consumed? || previous.canceled? || previous.expired?(now:))
      end

      record.update!(
        step_up_ceremony_transaction_ref: ceremony.transaction_id, scope: ceremony.required_scope,
        status: "PENDING", method: "email_otp",
        return_to: "/verification/email",
        discard_at: ceremony.expires_at, purge_eligible_at: ceremony.expires_at + 1.day,
      )
    end
  end
end
