# frozen_string_literal: true

module SocialLinkAccessBrowserValue
  SALT = "auth-app/social-link/browser/v1"

  def self.digest(browser_binding)
    unless browser_binding.is_a?(String) && SocialLinkStartMessageValue::REFERENCE_FORMAT.match?(browser_binding)
      raise ArgumentError, "Invalid Access browser binding"
    end

    key = Rails.application.key_generator.generate_key(SALT, 32)
    OpenSSL::HMAC.hexdigest("SHA256", key, browser_binding)
  end
  public_class_method :digest
end
