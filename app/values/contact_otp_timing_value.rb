# frozen_string_literal: true

module ContactOtpTimingValue
  SEND_COOLDOWN = 30.seconds
  RESEND_LIMIT = 3
  CODE_LIFETIME = 10.minutes
  FAILURE_LIMIT = 5
  ATTEMPT_WINDOW = 15.minutes
  LOCKOUT_DURATION = 15.minutes
  REREGISTRATION_OVERWRITE_WINDOW = 10.seconds
end
