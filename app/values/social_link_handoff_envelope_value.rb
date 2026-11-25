# frozen_string_literal: true

require "base64"
require "openssl"

module SocialLinkHandoffEnvelopeValue
  class Invalid < StandardError; end

  HEADER = Base64.urlsafe_encode64(
    '{"alg":"RSA-OAEP-256","enc":"A256GCM","typ":"base-app-social-link+jwe"}', padding: false,
  ).freeze
  OAEP = { rsa_padding_mode: "oaep", rsa_oaep_md: "sha256", rsa_mgf1_md: "sha256" }.freeze
  MAX_PAYLOAD_BYTES = 3_072
  MAX_ENVELOPE_BYTES = 5_120

  def self.seal(message, recipient:)
    unless message.is_a?(String) && message.bytesize.between?(1, MAX_PAYLOAD_BYTES) &&
        recipient.is_a?(OpenSSL::PKey::RSA) && !recipient.private? && recipient.n.num_bits == 3072
      raise Invalid, "Invalid social link envelope input"
    end

    secret = SecureRandom.random_bytes(32)
    nonce = SecureRandom.random_bytes(12)
    cipher = OpenSSL::Cipher.new("aes-256-gcm").encrypt
    cipher.key = secret
    cipher.iv = nonce
    cipher.auth_data = HEADER
    ciphertext = cipher.update(message) + cipher.final
    fields = [recipient.encrypt(secret, OAEP), nonce, ciphertext, cipher.auth_tag(16)]
    [HEADER, *fields.map { |field| Base64.urlsafe_encode64(field, padding: false) }].join(".")
  rescue OpenSSL::OpenSSLError, ArgumentError
    raise Invalid, "Social link envelope could not be sealed"
  end
  public_class_method :seal

  def self.open(envelope, recipient:)
    unless envelope.is_a?(String) && envelope.bytesize.between?(1, MAX_ENVELOPE_BYTES) &&
        recipient.is_a?(OpenSSL::PKey::RSA) && recipient.private? && recipient.n.num_bits == 3072
      raise Invalid, "Invalid social link envelope input"
    end

    fields = envelope.split(".", -1)
    raise Invalid, "Invalid social link envelope header" unless fields.size == 5 && fields.shift == HEADER

    wrapped, nonce, ciphertext, tag = fields.map { |field| decode(field) }
    unless wrapped.bytesize == 384 && nonce.bytesize == 12 && tag.bytesize == 16 &&
        ciphertext.bytesize.between?(1, MAX_PAYLOAD_BYTES)
      raise Invalid, "Invalid social link envelope fields"
    end

    secret = recipient.decrypt(wrapped, OAEP)
    raise Invalid, "Invalid social link content key" unless secret.bytesize == 32

    cipher = OpenSSL::Cipher.new("aes-256-gcm").decrypt
    cipher.key = secret
    cipher.iv = nonce
    cipher.auth_tag = tag
    cipher.auth_data = HEADER
    cipher.update(ciphertext) + cipher.final
  rescue OpenSSL::OpenSSLError, ArgumentError
    raise Invalid, "Social link envelope could not be authenticated"
  end
  public_class_method :open

  def self.decode(field)
    raise Invalid, "Invalid social link envelope encoding" unless /\A[A-Za-z0-9_-]+\z/.match?(field)

    decoded = Base64.urlsafe_decode64(field)
    raise Invalid, "Invalid social link envelope encoding" unless Base64.urlsafe_encode64(
      decoded,
      padding: false,
    ) == field

    decoded
  end
  private_class_method :decode
end
