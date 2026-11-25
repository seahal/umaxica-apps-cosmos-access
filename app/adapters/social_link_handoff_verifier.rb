# frozen_string_literal: true

class SocialLinkHandoffVerifier
  class Unavailable < StandardError; end

  def self.call(envelope:, browser_binding:, recipient: nil,
                jwks_client: BaseRelyingPartyJwksClient.new(surface: "app"))
    new(envelope:, browser_binding:, recipient:, jwks_client:).call
  end
  public_class_method :call

  def initialize(envelope:, browser_binding:, recipient:, jwks_client:)
    @envelope = envelope
    @browser_binding = browser_binding
    @recipient = recipient
    @jwks_client = jwks_client
  end

  public

  def call
    unless @browser_binding.is_a?(String) && SocialLinkStartMessageValue::REFERENCE_FORMAT.match?(@browser_binding)
      raise SocialLinkStartMessageValue::Invalid, "Missing Access browser binding"
    end

    plaintext = SocialLinkHandoffEnvelopeValue.open(@envelope, recipient: recipient_key)
    claims = SocialLinkStartMessageValue.verify(
      plaintext, type: SocialLinkStartMessageValue::HANDOFF_TYPE,
                 issuer: JumpRtSurface.return_origin("BASE_APP"), audience: JumpRtSurface.issuer_origin("AUTH_APP"),
                 key_lookup: ->(kid) { @jwks_client.public_key_for(kid:) },
    )
    unless ActiveSupport::SecurityUtils.secure_compare(
      claims.fetch("access_browser_digest"), SocialLinkAccessBrowserValue.digest(@browser_binding),
    )
      raise SocialLinkStartMessageValue::Invalid, "Access browser binding does not match"
    end

    claims
  rescue BaseRelyingPartyJwksClient::JwksUnavailable, BaseRelyingPartyJwksClient::InvalidKeySet,
         OpenSSL::PKey::PKeyError
    raise Unavailable, "Social link verification unavailable"
  rescue BaseRelyingPartyJwksClient::UnknownKid
    raise SocialLinkStartMessageValue::Invalid, "Unknown social link signing key"
  end

  private

  def recipient_key
    return @recipient if @recipient

    pem = Rails.application.credentials.dig(:social_link, :access_recipient_private_key)
    raise Unavailable, "Social link recipient key unavailable" unless pem.is_a?(String) && pem.present?

    OpenSSL::PKey.read(pem)
  end
end
