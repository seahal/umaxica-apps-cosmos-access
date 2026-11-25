# typed: false
# frozen_string_literal: true

require "jwt"

class BaseAppEmailRegistrationAnswerVerifier
  class Invalid < StandardError; end

  class Unavailable < StandardError; end

  TYPE = "registration-answer+jwt"
  TTL = 120
  MAX_BYTES = 2_048
  COMMON = %w(iss aud iat exp jti cer rto rsn).sort.freeze
  COMPLETED = (COMMON + %w(reg sub act rcp mth)).sort.freeze
  GOOGLE_COMPLETED = (COMPLETED + ["aep"]).sort.freeze
  REFERENCE = /\A[A-Za-z0-9_-]{43}\z/
  PUBLIC_ID = /\A[A-Za-z0-9_-]{21}\z/

  def initialize(jwks: BaseRelyingPartyJwksClient.new(surface: "app"))
    @jwks = jwks
  end

  public

  def verify_start_answer(token:, ceremony:, method: "email", now: Time.current)
    raise Invalid, "unsupported registration method" unless %w(email google apple).include?(method)

    claims = verified_claims(token, ceremony:, now:)
    raise Invalid, "invalid registration answer phase" unless claims["rto"] == "start"

    return claims.freeze if claims["rsn"] == "sign_in_instead" && claims.keys.sort == COMMON

    registration = claims["reg"]
    expected = (method == "google") ? GOOGLE_COMPLETED : COMPLETED
    unless claims.keys.sort == expected && claims["rsn"] == "completed" &&
        registration.is_a?(String) && PUBLIC_ID.match?(registration) &&
        claims["mth"] == method && claims["sub"] == registration && claims["act"] == registration &&
        claims["rcp"].is_a?(String) && PUBLIC_ID.match?(claims["rcp"])
      raise Invalid, "invalid registration completion"
    end
    if method == "google" && !(claims["aep"].is_a?(Integer) && claims["aep"] >= 0)
      raise Invalid, "invalid Google registration authentication epoch"
    end

    claims.freeze
  end

  private

  def verified_claims(token, ceremony:, now:)
    raise Invalid, "invalid registration answer" unless token.is_a?(String) && token.bytesize.between?(1, MAX_BYTES)

    _, header = JWT.decode(token, nil, false)
    unless header.keys.sort == %w(alg kid typ) && header["typ"] == TYPE && header["alg"] == "PS256" &&
        header["kid"].is_a?(String)
      raise Invalid, "invalid registration answer header"
    end

    claims, = JWT.decode(
      token, @jwks.public_key_for(kid: header.fetch("kid")), true, algorithms: ["PS256"],
                                                                   verify_expiration: false,
    )
    verify_common!(claims, ceremony:, now: now.to_i)
    claims
  rescue BaseRelyingPartyJwksClient::JwksUnavailable, BaseRelyingPartyJwksClient::InvalidKeySet
    raise Unavailable, "registration answer key unavailable"
  rescue BaseRelyingPartyJwksClient::UnknownKid, JWT::DecodeError, ArgumentError
    raise Invalid, "invalid registration answer"
  end

  def verify_common!(claims, ceremony:, now:)
    unless claims["iss"] == JumpRtSurface.return_origin("BASE_APP") &&
        claims["aud"] == JumpRtSurface.issuer_origin("AUTH_APP") && canonical_reference?(ceremony) &&
        claims["cer"] == ceremony &&
        claims["iat"].is_a?(Integer) && claims["exp"].is_a?(Integer) && claims["exp"] == claims["iat"] + TTL &&
        claims["exp"] > now && claims["iat"] <= now + 30 &&
        claims["jti"].is_a?(String) && claims["jti"].match?(/\A[0-9a-f-]{36}\z/)
      raise Invalid, "registration answer binding mismatch"
    end
  end

  def canonical_reference?(value)
    value.is_a?(String) && REFERENCE.match?(value) &&
      Base64.urlsafe_encode64(Base64.urlsafe_decode64(value), padding: false) == value
  end
end
