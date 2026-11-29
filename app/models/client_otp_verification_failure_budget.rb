# typed: false
# frozen_string_literal: true

# Limits OTP verification failures per app-surface destination to the shared limit inside a fixed
# window. The window starts at the first failure and is never extended by later failures. Counting
# is one INSERT ... ON CONFLICT statement so concurrent failures serialize on the row lock and the
# limit cannot be exceeded; a lost counter would reset the limit, which is why this is not in Valkey.
class ClientOtpVerificationFailureBudget
  CHANNELS = %i(email telephone).freeze
  PURPOSES = %i(sign_up authentication credential_registration enforcement_recovery withdrawal_reentry).freeze
  SCOPE_INDEX = :idx_client_otp_verification_failures_scope

  COUNT_FAILURE_SQL = <<~SQL.squish.freeze
    failure_count = CASE
      WHEN client_otp_verification_failures.window_expires_at <= EXCLUDED.updated_at THEN 1
      WHEN client_otp_verification_failures.failure_count < #{ContactOtpTimingValue::FAILURE_LIMIT}
        THEN client_otp_verification_failures.failure_count + 1
      ELSE client_otp_verification_failures.failure_count
    END,
    window_expires_at = CASE
      WHEN client_otp_verification_failures.window_expires_at <= EXCLUDED.updated_at
        THEN EXCLUDED.window_expires_at
      ELSE client_otp_verification_failures.window_expires_at
    END,
    updated_at = EXCLUDED.updated_at
  SQL

  public

  def verify!(purpose:, channel:, destination_digest:, valid:)
    raise ArgumentError, "unsupported OTP purpose" unless PURPOSES.include?(purpose)
    raise ArgumentError, "unsupported OTP channel" unless CHANNELS.include?(channel)
    unless destination_digest.is_a?(String) && destination_digest.match?(/\A[0-9a-f]{64}\z/)
      raise ArgumentError, "invalid OTP destination digest"
    end
    raise ArgumentError, "OTP comparison result must be boolean" unless [true, false].include?(valid)

    scope = { channel: channel.to_s, purpose: purpose.to_s, destination_digest: destination_digest }
    OpBaseAppRecord.connected_to(role: :writing) do
      valid ? verified_status(scope) : count_failure(scope)
    end
  end

  private

  def verified_status(scope)
    now = ClientOtpVerificationFailure.database_now
    locked =
      ClientOtpVerificationFailure.uncached do
        ClientOtpVerificationFailure.where(scope)
          .where(failure_count: ContactOtpTimingValue::FAILURE_LIMIT..)
          .where(ClientOtpVerificationFailure.arel_table[:window_expires_at].gt(now))
          .exists?
      end
    locked ? :locked : :verified
  end

  def count_failure(scope)
    now = ClientOtpVerificationFailure.database_now
    # Validations are skipped on purpose: the count must change in this one statement, and the check
    # constraints on the table enforce the row shape.
    window_expires_at = now + ContactOtpTimingValue::ATTEMPT_WINDOW
    result = ClientOtpVerificationFailure.upsert( # rubocop:disable Rails/SkipsModelValidations
      scope.merge(failure_count: 1, window_expires_at:, created_at: now, updated_at: now),
      unique_by: SCOPE_INDEX, on_duplicate: Arel.sql(COUNT_FAILURE_SQL), returning: %w(failure_count),
      record_timestamps: false,
    )
    count = result.rows.dig(0, 0)
    raise ActiveRecord::StatementInvalid, "OTP failure budget returned no count" unless count.is_a?(Integer)

    (count >= ContactOtpTimingValue::FAILURE_LIMIT) ? :locked : :invalid_code
  end
end
