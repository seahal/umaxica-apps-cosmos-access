# typed: false
# frozen_string_literal: true

require "base64"
require "openssl"
require "securerandom"

module BaseAppH3Envelope
  class Invalid < StandardError; end

  PROTECTED = Base64.urlsafe_encode64(
    '{"alg":"RSA-OAEP-256","enc":"A256GCM","typ":"base-app-h3+jwe"}', padding: false,
  ).freeze
  H1_PROTECTED = Base64.urlsafe_encode64(
    '{"alg":"RSA-OAEP-256","enc":"A256GCM","typ":"base-app-email-h1+jwe"}', padding: false,
  ).freeze
  OAEP = { rsa_padding_mode: "oaep", rsa_oaep_md: "sha256", rsa_mgf1_md: "sha256" }.freeze
  MAX_PAYLOAD_BYTES = 24_000

  def self.encrypt(signed_h3, recipient_key: BaseAppH3DevelopmentKeys.recipient_public_key, protected: PROTECTED)
    unless signed_h3.is_a?(String) && signed_h3.bytesize.between?(1, MAX_PAYLOAD_BYTES)
      raise Invalid, "invalid H3 payload size"
    end

    key = SecureRandom.random_bytes(32)
    nonce = SecureRandom.random_bytes(12)
    cipher = OpenSSL::Cipher.new("aes-256-gcm").encrypt
    cipher.key = key
    cipher.iv = nonce
    cipher.auth_data = protected
    encrypted = cipher.update(signed_h3) + cipher.final
    segments = [recipient_key.encrypt(key, OAEP), nonce, encrypted, cipher.auth_tag(16)]
    ([protected] + segments.map { |segment| Base64.urlsafe_encode64(segment, padding: false) }).join(".")
  rescue OpenSSL::OpenSSLError
    raise Invalid, "H3 encryption failed"
  end
  public_class_method :encrypt
end
