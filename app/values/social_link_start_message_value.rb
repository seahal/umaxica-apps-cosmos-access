# frozen_string_literal: true

require "jwt"

module SocialLinkStartMessageValue
  CHALLENGE_TYPE = "settings-social-link-challenge+jwt"
  HANDOFF_TYPE = "settings-social-link-handoff+jwt"
  TTL_SECONDS = 60
  MAX_CLOCK_SKEW_SECONDS = 5
  COMMON_FIELDS = %w(iss aud iat exp flow_id flow_version challenge_id access_browser_digest).freeze
  REFERENCE_FORMAT = /\A[A-Za-z0-9_-]{43}\z/

  class Invalid < StandardError; end

  def self.issue(type:, issuer:, audience:, issuer_id:, attributes:, deadline:, now: Time.current)
    claims = {
      "iss" => issuer, "aud" => audience, "iat" => now.to_i, "exp" => [now.to_i + TTL_SECONDS, deadline.to_i].min,
    }.merge(attributes)
    validate!(claims, type:, issuer:, audience:, now: now.to_i)
    JitSecurityJwtKeyring.encode(claims, typ: type, issuer_id:)
  end
  public_class_method :issue

  def self.verify(token, type:, issuer:, audience:, key_lookup:, now: Time.current)
    raise Invalid, "Invalid social link message size" unless
      token.is_a?(String) && token.ascii_only? && token.bytesize.between?(1, 3_072)

    _, header = JWT.decode(token, nil, false)
    unless header.keys.sort == %w(alg kid typ) && header["alg"] == "PS256" &&
        header["typ"] == type && header["kid"].is_a?(String) && header["kid"].present?
      raise Invalid, "Invalid social link message header"
    end

    key = key_lookup.call(header.fetch("kid"))
    raise Invalid, "Unknown social link signing key" unless key

    claims, = JWT.decode(token, key, true, algorithms: ["PS256"], verify_expiration: false)
    validate!(claims, type:, issuer:, audience:, now: now.to_i)
    claims.freeze
  rescue JWT::DecodeError, TypeError, ArgumentError
    raise Invalid, "Invalid social link message"
  end
  public_class_method :verify

  def self.validate!(claims, type:, issuer:, audience:, now:)
    fields =
      case type
      when CHALLENGE_TYPE then COMMON_FIELDS
      when HANDOFF_TYPE then COMMON_FIELDS + ["attempt_ref"]
      else raise Invalid, "Unknown social link message type"
      end
    unless claims.is_a?(Hash) && claims.keys.sort == fields.sort &&
        claims["iss"] == issuer && claims["aud"] == audience && valid_deadline?(claims, now) &&
        valid_flow?(claims)
      raise Invalid, "Invalid social link claims"
    end

    return unless type == HANDOFF_TYPE && !REFERENCE_FORMAT.match?(claims["attempt_ref"].to_s)

    raise Invalid, "Invalid social link attempt reference"

  end
  private_class_method :validate!

  def self.valid_deadline?(claims, now)
    issued_at = claims["iat"]
    expires_at = claims["exp"]
    issued_at.is_a?(Integer) && expires_at.is_a?(Integer) &&
      issued_at <= now + MAX_CLOCK_SKEW_SECONDS && expires_at > now &&
      (expires_at - issued_at).between?(1, TTL_SECONDS)
  end
  private_class_method :valid_deadline?

  def self.valid_flow?(claims)
    claims["flow_id"].is_a?(String) && /\A[A-Za-z0-9_-]{21}\z/.match?(claims["flow_id"]) &&
      claims["flow_version"].eql?(0) && claims["challenge_id"].is_a?(String) &&
      REFERENCE_FORMAT.match?(claims["challenge_id"]) && claims["access_browser_digest"].is_a?(String) &&
      /\A[0-9a-f]{64}\z/.match?(claims["access_browser_digest"])
  end
  private_class_method :valid_flow?
end
