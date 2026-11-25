# frozen_string_literal: true

module SettingsSocialLinkCallbackCookieValue
  PURPOSE = "auth-app/settings-social-link/callback/v1"
  STATE_FORMAT = /\A[A-Za-z0-9_-]{32,128}\z/
  MAX_VALUE_BYTES = 3_800

  def self.name(state)
    validate_state!(state)
    "__Host-settings-social-link-#{Digest::SHA256.hexdigest(state)}"
  end
  public_class_method :name

  def self.seal(state:, browser_binding:, context:, expires_at:)
    validate_state!(state)
    value = encryptor.encrypt_and_sign(
      { "browser" => SocialLinkAccessBrowserValue.digest(browser_binding), "context" => context },
      purpose: name(state), expires_at:,
    )
    raise ArgumentError, "Social link callback cookie exceeds size limit" if value.bytesize > MAX_VALUE_BYTES

    value
  end
  public_class_method :seal

  def self.open(value, state:, browser_binding:)
    return unless state.is_a?(String) && STATE_FORMAT.match?(state)
    return unless value.is_a?(String) && value.bytesize.between?(1, MAX_VALUE_BYTES)
    return unless browser_binding.is_a?(String) && SocialLinkStartMessageValue::REFERENCE_FORMAT.match?(browser_binding)

    payload = encryptor.decrypt_and_verify(value, purpose: name(state))
    return unless payload
    return unless ActiveSupport::SecurityUtils.secure_compare(
      payload.fetch("browser"), SocialLinkAccessBrowserValue.digest(browser_binding),
    )

    payload.fetch("context")
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end
  public_class_method :open

  def self.validate_state!(state)
    return if state.is_a?(String) && STATE_FORMAT.match?(state)

    raise ArgumentError, "Invalid social link OAuth state"
  end
  private_class_method :validate_state!

  def self.encryptor
    key = Rails.application.key_generator.generate_key(PURPOSE, 32)
    ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON, url_safe: true)
  end
  private_class_method :encryptor
end
