# frozen_string_literal: true

require "rotp"

class ClientFirstTotpEnrollment < OpBaseAppRecord
  MAX_FAILURES = 5

  validates :browser_digest, :attempt_digest, presence: true, length: { maximum: 64 }
  validates :payload, :expires_at, presence: true
  encrypts :payload

  def self.issue!(browser_key:, reference:, ceremony:, subject:, expires_at:, flow: "first")
    find_or_create_by!(
      browser_digest: Digest::SHA256.hexdigest(browser_key), attempt_digest: Digest::SHA256.hexdigest(reference),
    ) do |enrollment|
      enrollment.expires_at = expires_at
      enrollment.payload = JSON.generate(
        attempt_ref: reference, cer: ceremony, sub: subject, totp_seed: ROTP::Base32.random_base32(32), flow:,
      )
    end
  end

  public_class_method :issue!

  public

  def live?(now:)
    expires_at > now && status != "locked"
  end

  def pending?
    status == "pending"
  end

  def data
    JSON.parse(payload)
  end

  def confirm_code!(code)
    with_lock do
      now = OpBaseAppRecord.database_now
      next :unavailable unless live?(now:)
      next :ready if %w(verified submitted).include?(status)

      attributes = data
      timestamp = ROTP::TOTP.new(attributes.fetch("totp_seed")).verify(code, at: now) if
        code.is_a?(String) && /\A[0-9]{6}\z/.match?(code)
      if timestamp
        update!(status: "verified", payload: JSON.generate(attributes.merge("totp_at" => timestamp)))
        next :ready
      end

      attempts = failures + 1
      if attempts == MAX_FAILURES
        update!(status: "locked", failures: attempts, payload: "{}")
        next :unavailable
      end
      update!(failures: attempts)
      :invalid_code
    end
  end

  def acknowledge!(reference)
    with_lock do
      next false unless live?(now: OpBaseAppRecord.database_now)
      next data.fetch("result_ref") == reference if status == "submitted"
      next false unless status == "verified"

      update!(status: "submitted", payload: JSON.generate(result_ref: reference))
      true
    end
  end
end
