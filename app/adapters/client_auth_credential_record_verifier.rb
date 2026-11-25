# typed: false
# frozen_string_literal: true

require "jwt"

# Verifies the immutable Governance-stored passkey envelope against Access's own signing keys.
class ClientAuthCredentialRecordVerifier
  Result =
    Data.define(:status, :claims, :reason) do
      def verified? = status == :verified

      def unavailable? = status == :unavailable
    end

  TOKEN_TYPE = "base-auth-credential+jwt"
  DEVELOPMENT_H3_KID = "development-auth-app-credential-record-ps256-v1"
  ALGORITHM = JitSecurityJwtJwk::ALGORITHM
  CLAIMS = %w(iss aud iat sub realm credential_id public_key user_handle backup_eligible sign_count version).freeze
  FORBIDDEN_HEADERS = %w(crit jku jwk x5u x5c zip).freeze
  BASE64URL_PATTERN = /\A[A-Za-z0-9_-]+\z/
  MAX_TOKEN_BYTES = 16_384
  MAX_SIGN_COUNT = 4_294_967_295

  def initialize(token:, realm: :app, now: Time.current)
    @token = token
    @realm = realm
    @now = now.to_i
  end

  public

  def call
    return invalid("token") unless valid_token?

    unverified, header = JWT.decode(token, nil, false)
    return invalid("header") unless valid_header?(header)
    return invalid("issuer") unless unverified.is_a?(Hash) && unverified["iss"] == issuer

    key = verification_key(header.fetch("kid"))
    return invalid("kid") unless key

    claims, = JWT.decode(token, key, true, decode_options)
    return invalid("claims") unless valid_claims?(claims)

    if @realm == :app && header.fetch("kid") != DEVELOPMENT_H3_KID
      # Telephone records wrap the encoded WebAuthn key in a transport encoding.
      public_key = Base64.urlsafe_decode64(claims.fetch("public_key"))
      return invalid("public_key") unless base64url_within?(public_key, 2_048)

      claims["public_key"] = public_key
    end

    Result.new(status: :verified, claims: claims.freeze, reason: nil)
  rescue BaseAppH3DevelopmentKeys::Unavailable
    Result.new(status: :unavailable, claims: nil, reason: "credential_record_key")
  rescue JWT::DecodeError, OpenSSL::PKey::PKeyError, ArgumentError, TypeError
    invalid("signature")
  end

  private

  attr_reader :token, :now

  def valid_token?
    token.is_a?(String) && token.present? && token.ascii_only? && token.bytesize <= MAX_TOKEN_BYTES
  end

  def valid_header?(header)
    header.is_a?(Hash) && header["alg"] == ALGORITHM && header["typ"] == TOKEN_TYPE &&
      header["kid"].is_a?(String) && header["kid"].present? &&
      (header.keys.map(&:to_s) & FORBIDDEN_HEADERS).empty?
  end

  def decode_options
    {
      algorithms: [ALGORITHM],
      required_claims: CLAIMS,
      verify_expiration: false,
      verify_not_before: false,
      verify_iat: false,
      leeway: 0,
      verify_iss: true,
      iss: issuer,
      verify_aud: true,
      aud: audience,
    }
  end

  def valid_claims?(claims)
    claims.is_a?(Hash) && claims.keys.sort == CLAIMS.sort &&
      claims["iss"] == issuer && claims["aud"] == audience && claims["realm"] == @realm.to_s &&
      valid_public_id?(claims["sub"]) &&
      base64url_within?(claims["credential_id"], 1_023) &&
      base64url_within?(claims["public_key"], 2_048) &&
      base64url_within?(claims["user_handle"], 64) &&
      [true, false].include?(claims["backup_eligible"]) && claims["version"] == 1 &&
      claims["sign_count"].is_a?(Integer) && claims["sign_count"].between?(0, MAX_SIGN_COUNT) &&
      claims["iat"].is_a?(Integer) && claims["iat"] <= now + 30
  end

  def valid_public_id?(value)
    value.is_a?(String) && ClientAuthCredentialRecordJwt::SUBJECT_FORMATS.fetch(@realm).match?(value)
  end

  def base64url_within?(value, limit)
    return false unless value.is_a?(String) && BASE64URL_PATTERN.match?(value)

    Base64.urlsafe_decode64(value).bytesize.between?(1, limit)
  rescue ArgumentError
    false
  end

  def verification_key(kid)
    unless @realm == :app && kid == DEVELOPMENT_H3_KID
      return JitSecurityJwtKeyring.public_key_for(kid, issuer_id: issuer_id)
    end

    BaseAppH3DevelopmentKeys.record_private_key.public_key
  end

  def issuer
    JumpRtSurface.issuer_origin(ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(@realm))
  end

  def issuer_id
    JitSecurityJwtRegistry.surface(ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(@realm)).id
  end

  def audience
    JumpRtSurface.return_origin(ClientAuthCredentialRecordJwt::BASE_SURFACES.fetch(@realm))
  end

  def invalid(reason)
    Result.new(status: :invalid, claims: nil, reason:)
  end
end
