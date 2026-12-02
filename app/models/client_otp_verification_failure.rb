# typed: false
# frozen_string_literal: true

# One row per OTP destination scope that failed verification inside a fixed window. Only the
# destination digest is stored. ClientOtpVerificationFailureBudget is the only writer.
class ClientOtpVerificationFailure < OpBaseAppRecord
  validates :channel, inclusion: { in: %w(email telephone) }
  validates :purpose, :destination_digest, :window_expires_at, presence: true
  # Mirrors chk_client_otp_verification_failures_count.
  validates :failure_count, numericality: { only_integer: true, in: 1..ContactOtpTimingValue::FAILURE_LIMIT }

  scope :expired_at, ->(time) { where(arel_table[:window_expires_at].lteq(time)) }
end
