# typed: false
# frozen_string_literal: true

require "base64"
require "json"
require "jwt"

module DisplaySnapshotCodec
  ALGORITHM = "PS256"
  TYPE = "umaxica-display-snapshot+jwt"
  InvalidSnapshot = Class.new(StandardError)
  VERSION = 1
  TTL_SECONDS = 300
  MAX_BYTES = 3072

  DOMAINS = { "app" => "umaxica.app", "com" => "umaxica.com", "org" => "umaxica.org" }.freeze
  VALUES = {
    "region" => %w(jp us),
    "theme" => %w(light dark system),
    "language" => %w(ja en),
    "timezone" => %w(Etc/UTC Asia/Tokyo America/New_York America/Chicago America/Denver
                     America/Los_Angeles America/Anchorage Pacific/Honolulu),
    "currency" => %w(usd jpy),
    "date_format" => %w(iso uk us),
    "time_format" => %w(12 24),
    "motion" => %w(standard reduced),
    "density" => %w(standard compact),
    "page_size" => %w(10 20 50 100 infinity),
    "screen" => %w(standard),
  }.transform_values(&:freeze).freeze

  module_function

  def decode(token, realm:, now:)
    unless token.is_a?(String) && token.bytesize.between?(1, MAX_BYTES)
      raise InvalidSnapshot, "invalid snapshot size"
    end

    realm = realm.to_s
    DOMAINS.fetch(realm)
    header, claims = parsed_segments(token)
    unless valid_header?(header) && valid_claims?(claims, realm, now.to_i)
      raise InvalidSnapshot, "invalid snapshot header or claims"
    end

    key = yield(header.fetch("kid"))

    JWT.decode(token, key, true, algorithm: ALGORITHM, verify_expiration: false)
    claims.fetch("display")
  rescue JWT::DecodeError, JSON::ParserError, OpenSSL::PKey::PKeyError, ArgumentError
    raise InvalidSnapshot, "invalid snapshot encoding or signature", cause: nil
  end

  def parsed_segments(token)
    segments = token.split(".", -1)
    return [] unless segments.length == 3 && segments.all? { |segment| /\A[A-Za-z0-9_-]+\z/.match?(segment) }

    segments.first(2).map! do |segment|
      JSON.parse(Base64.urlsafe_decode64(segment), allow_duplicate_key: false, max_nesting: 4)
    end
  end

  def valid_header?(header)
    header.is_a?(Hash) && header.keys.sort == %w(alg kid typ) &&
      header["alg"] == ALGORITHM && header["typ"] == TYPE &&
      header["kid"].is_a?(String) && header["kid"].match?(/\A[\x21-\x7E]{1,128}\z/)
  end

  def valid_claims?(claims, realm, now)
    return false unless claims.is_a?(Hash) && claims.keys.sort == %w(aud display exp iat iss realm v)
    return false unless claims["v"].eql?(VERSION) && claims["realm"] == realm

    return false unless claims["iss"] == "https://www.#{DOMAINS.fetch(realm)}" &&
      claims["aud"] == "urn:umaxica:display-snapshot-reader:#{realm}"

    issued_at = claims["iat"]
    expires_at = claims["exp"]
    issued_at.is_a?(Integer) && expires_at.is_a?(Integer) &&
      issued_at <= now && now < expires_at && expires_at - issued_at == TTL_SECONDS &&
      valid_display?(claims["display"])
  end

  def valid_display?(values)
    values.is_a?(Hash) && values.all? { |field, value| VALUES[field]&.include?(value) }
  end

  private_class_method :parsed_segments, :valid_header?, :valid_claims?, :valid_display?
end
