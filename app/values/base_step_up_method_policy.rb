# frozen_string_literal: true

# Base step-up uses the same realm and Security Mode matrix in Access and Governance.
module BaseStepUpMethodPolicy
  NORMAL = SecurityModeConfigurable::NORMAL
  ADVANCED = SecurityModeConfigurable::ADVANCED
  METHODS = {
    ["app", NORMAL].freeze => { passkey: "passkey", email_otp: "email", totp: "totp" }.freeze,
    ["app", ADVANCED].freeze => { passkey: "passkey" }.freeze,
    ["org", ADVANCED].freeze => { passkey: "passkey" }.freeze,
  }.freeze
  UNAVAILABLE = {}.freeze

  def self.for(realm:, security_mode_id:)
    METHODS.fetch([realm, security_mode_id], UNAVAILABLE)
  end
  public_class_method :for
end
