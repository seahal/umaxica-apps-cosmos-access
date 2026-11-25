# typed: false
# frozen_string_literal: true

require "json"
require "jit_security_jwt_key_material"
require "jit_security_jwt_registry"

module JitSecurityJwtKeyring
  module_function

  ALGORITHM = JitSecurityJwtJwk::ALGORITHM

  def active_kid(issuer_id = "auth")
    JitSecurityJwtRegistry.issuer(issuer_id).current_kid ||
      raise(JitSecurityJwtRegistry::ConfigurationError, "#{issuer_id} active kid is not configured")
  end

  def private_key_for_active(issuer_id = "auth")
    private_key_for(active_kid(issuer_id), issuer_id: issuer_id)
  end

  def public_key_for_active(issuer_id = "auth")
    public_key_for(active_kid(issuer_id), issuer_id: issuer_id)
  end

  def private_key_for(kid, issuer_id: "auth")
    JitSecurityJwtRegistry.private_key_for(issuer_id, kid)
  end

  def public_key_for(kid, issuer_id: "auth")
    JitSecurityJwtRegistry.public_key_for(issuer_id, kid)
  end

  # The JOSE `typ` is always supplied by the caller; it is never derived from
  # payload claims, so no token family can type itself through its body.
  def encode(payload, typ:, issuer_id: "auth", algorithm: ALGORITHM)
    raise ArgumentError, "JOSE typ is required" if typ.blank?
    unless JitSecurityJwtJwk::SUPPORTED_ALGORITHMS.include?(algorithm)
      raise ArgumentError, "unsupported JWT signing algorithm: #{algorithm.inspect}"
    end

    record = JitSecurityJwtRegistry.issuer(issuer_id)
    kid = active_kid(issuer_id)
    key_record = record.current_key
    unless key_record&.public_jwk&.fetch("alg", nil) == algorithm
      raise JitSecurityJwtRegistry::ConfigurationError,
            "#{issuer_id} active key algorithm does not match requested #{algorithm}"
    end
    pk = private_key_for(kid, issuer_id: issuer_id)
    raise JitSecurityJwtRegistry::ConfigurationError, "Missing private key for kid: #{kid}" if pk.nil?

    JWT.encode(payload, pk, algorithm, { kid: kid, alg: algorithm, typ: typ })
  end

  def parse_header(token)
    JitSecurityJwtRegistry.parse_header(token)
  end

  def parse_keyset(raw)
    return {} if raw.blank?

    parsed = JSON.parse(raw)
    return parsed if parsed.is_a?(Hash)

    {}
  rescue JSON::ParserError
    {}
  end

  def decode_key(base64_der)
    return nil if base64_der.blank?

    JitSecurityJwtKeyMaterial.decode_private_key(base64_der)
  rescue JitSecurityJwtKeyMaterial::Error
    nil
  end
end
