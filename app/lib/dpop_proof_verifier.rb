# typed: false
# frozen_string_literal: true

require "jwt"

class DpopProofVerifier
  SUPPORTED_ALGORITHMS = %w(PS256).freeze
  MAX_PAST_IAT_SECONDS = 60
  MAX_FUTURE_IAT_SECONDS = 30
  MAX_JTI_BYTES = 256
  # RFC 9449 section 4.2 sets no minimum length; replay detection enforces uniqueness
  # (adr/dpop-proof-request-binding.md).
  MIN_JTI_BYTES = 1
  MAX_PROOF_BYTES = 8 * 1024
  MAX_JWK_JSON_BYTES = 8 * 1024
  MIN_RSA_BITS = 2048
  RSA_PUBLIC_PARAMETERS = %w(e kty n).freeze
  RSA_OPTIONAL_PUBLIC_PARAMETERS = %w(alg kid use).freeze
  RSA_PRIVATE_PARAMETERS = %w(d p q dp dq qi oth).freeze
  DPOP_HEADER_PARAMETERS = %w(alg jwk typ).freeze

  Result =
    Struct.new(:valid, :error, :jwk, :jkt, keyword_init: true) do
      def valid? = valid
    end

  # record_jti:
  #   true  -- persist the jti for replay detection (login, refresh, token
  #           exchange, step-up; low-frequency, security-critical paths).
  #   false -- stateless validation with no DB write. Used for per-request API
  #           access where binding is already enforced by cnf.jkt + ath, and a
  #           write per request would be a hot-path cost. The jti claim is still
  #           required (RFC 9449, section 4.2) but its uniqueness is not tracked.
  # consume_nonce: false checks a supplied nonce without spending it, for a nonce challenge answered
  # before the request is otherwise processed (adr/dpop-nonce-challenge-before-client-assertion.md).
  def initialize(proof_jwt:, request_method:, request_uri:, access_token: nil, resource_type: "client",
                 record_jti: true, require_nonce: false, consume_nonce: true)
    @proof_jwt = proof_jwt.to_s
    @request_method = request_method.to_s.upcase
    @request_uri = request_uri.to_s
    @access_token = access_token
    @resource_type = resource_type
    @record_jti = record_jti
    @consume_nonce = consume_nonce
    @require_nonce = require_nonce
  end

  public

  def call
    header, payload, jwk = decode_and_authenticate_header
    return header if header.is_a?(Result)

    binding_error = verify_request_binding(payload)
    return binding_error if binding_error

    ath_error = verify_access_token_hash(payload)
    return ath_error if ath_error

    jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    replay_error = verify_jti_and_nonce(payload, jkt: jkt)
    return replay_error if replay_error

    Result.new(valid: true, error: nil, jwk: jwk, jkt: jkt)
  rescue JWT::DecodeError, OpenSSL::PKey::PKeyError, ArgumentError, JSON::ParserError
    invalid("proof_validation_error")
  end

  private

  def invalid(error, jkt: nil, jwk: nil)
    Result.new(valid: false, error: error, jkt: jkt, jwk: jwk)
  end

  # NOTE: The proof key intentionally comes from the `jwk` header (RFC 9449 proof of possession).
  # It proves possession only and is never trusted as an identity key; `jku`, `x5u` and `x5c` are
  # never used to locate a key.
  def decode_and_authenticate_header
    return invalid("missing_proof") if @proof_jwt.blank?
    return invalid("proof_too_large") if @proof_jwt.bytesize > MAX_PROOF_BYTES

    header, payload = decode_unverified
    return invalid("malformed_proof") if header.nil? || payload.nil?
    return invalid("invalid_typ") unless header["typ"] == "dpop+jwt"
    return invalid("unsupported_alg") unless SUPPORTED_ALGORITHMS.include?(header["alg"])
    return invalid("unsupported_header_parameter") unless (header.keys - DPOP_HEADER_PARAMETERS).empty?
    return invalid("missing_jwk") if header["jwk"].blank?
    return invalid("jwk_too_large") if JSON.generate(header["jwk"]).bytesize > MAX_JWK_JSON_BYTES

    jwk = header["jwk"].to_h
    return invalid("private_key_in_jwk") if (jwk.keys.map(&:to_s) & RSA_PRIVATE_PARAMETERS).any?
    return invalid("invalid_jwk") unless rsa_public_jwk?(jwk)
    return invalid("invalid_signature") unless verify_signature(jwk)

    [header, payload, jwk]
  end

  def verify_request_binding(payload)
    return invalid("missing_htm") if payload["htm"].blank?
    return invalid("htm_mismatch") unless payload["htm"].to_s.upcase == @request_method
    return invalid("missing_htu") if payload["htu"].blank?
    return invalid("htu_mismatch") unless htu_matches?(payload["htu"])
    return invalid("missing_iat") unless payload["iat"].is_a?(Integer)
    return invalid("iat_out_of_window") unless iat_within_window?(payload["iat"])

    nil
  end

  def verify_access_token_hash(payload)
    return nil if @access_token.blank?

    expected_ath = JitSecurityJwtThumbprintCalculator.ath(@access_token)
    return invalid("missing_ath") if payload["ath"].blank?
    return invalid("ath_mismatch") unless payload["ath"] == expected_ath

    nil
  end

  def verify_jti_and_nonce(payload, jkt:)
    # jti is REQUIRED on every proof, but its uniqueness is only persisted on
    # stateful paths (record_jti: true). Per-request validation stays stateless.
    return invalid("missing_jti") if payload["jti"].blank?
    return invalid("invalid_jti") unless payload["jti"].is_a?(String) &&
      payload["jti"].bytesize.between?(MIN_JTI_BYTES, MAX_JTI_BYTES)

    if @record_jti
      replay_result = record_jti(payload["jti"], jkt: jkt, payload: payload)
      return replay_result unless replay_result.valid?
    end

    if @require_nonce && payload["nonce"].blank?
      return Result.new(valid: false, error: "nonce_required", jkt: jkt)
    end

    nonce_result = verify_nonce(payload["nonce"], jkt:, payload:)
    return nonce_result unless nonce_result.valid?

    nil
  end

  def record_jti(jti, jkt:, payload:)
    return Result.new(valid: false, error: "missing_jti") if jti.blank?

    recorded = DpopJtiReplayGuard.record!(
      jti,
      resource_type: @resource_type,
      jkt: jkt,
      htm: payload["htm"],
      htu: normalize_uri(payload["htu"]),
    )
    return Result.new(valid: true, error: nil) if recorded

    Result.new(valid: false, error: "jti_replay")
  end

  def verify_nonce(nonce, jkt:, payload:)
    return Result.new(valid: true, error: nil) if nonce.blank?

    binding = {
      resource_type: @resource_type,
      jkt:,
      htm: payload.fetch("htm").to_s.upcase,
      htu: normalize_uri(payload.fetch("htu")),
    }
    usable =
      if @consume_nonce
        DpopNonceService.verify(nonce, **binding)
      else
        DpopNonceService.usable?(nonce, **binding)
      end
    return Result.new(valid: true, error: nil) if usable

    Result.new(valid: false, error: "nonce_invalid", jkt: jkt)
  end

  def rsa_public_jwk?(jwk)
    parameters = jwk.to_h.transform_keys(&:to_s)
    return false unless parameters["kty"] == "RSA"
    return false unless (parameters.keys - RSA_PUBLIC_PARAMETERS - RSA_OPTIONAL_PUBLIC_PARAMETERS).empty?
    return false unless RSA_PUBLIC_PARAMETERS.all? { |name|
      parameters[name].is_a?(String) && parameters[name].present?
    }
    return false if parameters.key?("use") && parameters["use"] != "sig"
    return false if parameters.key?("alg") && SUPPORTED_ALGORITHMS.exclude?(parameters["alg"])
    return false if parameters.key?("kid") && !parameters["kid"].is_a?(String)

    key = JWT::JWK.import(parameters).public_key
    key.is_a?(OpenSSL::PKey::RSA) && key.n.num_bits >= MIN_RSA_BITS && key.e == 65_537
  rescue JWT::JWKError, OpenSSL::PKey::PKeyError, ArgumentError
    false
  end

  def decode_unverified
    segments = @proof_jwt.split(".")
    return [nil, nil] unless segments.size == 3

    header = JSON.parse(Base64.urlsafe_decode64(pad_base64(segments[0])))
    payload = JSON.parse(Base64.urlsafe_decode64(pad_base64(segments[1])))
    [header, payload]
  rescue ArgumentError, JSON::ParserError
    [nil, nil]
  end

  def pad_base64(str)
    str += "=" * (4 - (str.length % 4)) unless str.length % 4 == 0
    str
  end

  def verify_signature(jwk)
    jwk_obj = JWT::JWK.import(jwk)
    JWT.decode(
      @proof_jwt, jwk_obj.public_key, true, {
        algorithms: ["PS256"],
        verify_expiration: false,
        verify_not_before: false,
      },
    )
    true
  rescue JWT::VerificationError, JWT::DecodeError
    false
  end

  # RFC 9449 section 4.3 check 9: htu matches the request URI ignoring query and fragment.
  # Credentials in the authority are never part of an HTTP request URI, so they stay refused.
  def htu_matches?(htu)
    return false if URI.parse(htu).userinfo.present?

    normalize_uri(@request_uri) == normalize_uri(htu)
  rescue URI::Error
    false
  end

  # Drops query and fragment and lowercases scheme and host (RFC 3986 section 6.2.2.1); the path
  # stays case-sensitive.
  def normalize_uri(uri_string)
    uri = URI.parse(uri_string)
    port_part =
      if uri.port.present? && uri.port != uri.default_port
        ":#{uri.port}"
      else
        ""
      end
    "#{uri.scheme.to_s.downcase}://#{uri.host.to_s.downcase}#{port_part}#{uri.path}"
  end

  def iat_within_window?(iat)
    now = Time.current.to_i
    (now - MAX_PAST_IAT_SECONDS) <= iat && iat <= (now + MAX_FUTURE_IAT_SECONDS)
  end
end
