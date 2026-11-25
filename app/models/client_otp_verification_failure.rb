# typed: false
# frozen_string_literal: true

# One row per OTP destination scope that failed verification inside a fixed window. Only the
# destination digest is stored. ClientOtpVerificationFailureBudget is the only writer.
class ClientOtpVerificationFailure < OpBaseAppRecord
  scope :expired_at, ->(time) { where(arel_table[:window_expires_at].lteq(time)) }
end
