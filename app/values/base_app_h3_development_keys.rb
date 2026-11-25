# typed: false
# frozen_string_literal: true

# Local keys provisioned outside Git. Hosted H3 requires a separate key provider.
module BaseAppH3DevelopmentKeys
  class Unavailable < StandardError; end

  def self.recipient_public_key
    read_key("base-app-h3-decryption-public", private_key: false)
  end

  def self.h1_recipient_public_key
    read_key("base-app-h1-decryption-public", private_key: false)
  end

  def self.record_private_key
    read_key("auth-app-credential-record-signing", private_key: true)
  end

  public_class_method :h1_recipient_public_key, :recipient_public_key, :record_private_key

  def self.read_key(name, private_key:)
    raise Unavailable, "development H3 keys are unavailable" unless Rails.env.development?

    path = Rails.root.join("config", "credentials", "development-#{name}.key")
    key = OpenSSL::PKey.read(path.binread)
    unless key.is_a?(OpenSSL::PKey::RSA) && key.n.num_bits >= 3072 && key.private? == private_key
      raise Unavailable, "invalid development H3 key"
    end

    key
  rescue OpenSSL::PKey::PKeyError, SystemCallError
    raise Unavailable, "development H3 key could not be loaded"
  end
  private_class_method :read_key
end
