# typed: false
# frozen_string_literal: true

require "openssl"
require "base64"
require "json"

class JitSecurityJwtThumbprintCalculator
  def self.calculate(jwk)
    jwk = jwk.to_h if jwk.respond_to?(:to_h)
    jwk = jwk.transform_keys(&:to_s) if jwk.is_a?(Hash)
    ordered =
      case jwk["kty"]
      when "EC"
        { "crv" => jwk["crv"], "kty" => jwk["kty"], "x" => jwk["x"], "y" => jwk["y"] }
      when "RSA"
        { "e" => jwk["e"], "kty" => jwk["kty"], "n" => jwk["n"] }
      else
        raise ArgumentError, "Unsupported JWK key type"
      end
    unless ordered.values.all? { |value| value.is_a?(String) && value.present? }
      raise ArgumentError, "JWK is missing required thumbprint fields"
    end

    json = JSON.generate(ordered)
    digest = OpenSSL::Digest.digest("SHA256", json)
    Base64.urlsafe_encode64(digest, padding: false)
  end

  def self.ath(access_token)
    digest = OpenSSL::Digest.digest("SHA256", access_token.to_s)
    Base64.urlsafe_encode64(digest, padding: false)
  end
  public_class_method :calculate, :ath
end
