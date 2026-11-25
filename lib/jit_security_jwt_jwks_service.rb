# typed: false
# frozen_string_literal: true

require "jwt"
require "json"
require "jit_security_jwt_jwk"
require "jit_security_jwt_registry"

module JitSecurityJwtJwksService
  module_function

  REQUIRED_JWK_FIELDS = JitSecurityJwtJwk::REQUIRED_PUBLIC_FIELDS
  PRIVATE_JWK_FIELDS = JitSecurityJwtJwk::PRIVATE_FIELDS

  def jwk_set(namespace = nil)
    return JitSecurityJwtRegistry.jwks_for("auth") if namespace.blank?

    normalized_namespace = JitSecurityJwtRegistry.normalize_namespace(namespace)
    surface_keys = JitSecurityJwtRegistry.jwks_for("surface:#{normalized_namespace}").fetch(:keys)
    return { keys: surface_keys } unless JitSecurityJwtRegistry::OIDC_RS256_NAMESPACES.include?(normalized_namespace)

    rs256_issuer_id = "oidc_rs256:#{normalized_namespace}"
    rs256_record = JitSecurityJwtRegistry.issuers.fetch(rs256_issuer_id, nil)
    rs256_keys = rs256_record ? rs256_record.jwks.fetch(:keys) : []
    { keys: surface_keys + rs256_keys }
  end

  def normalized_public_jwk(entry)
    JitSecurityJwtJwk.normalize_public(entry)
  rescue JitSecurityJwtJwk::Error
    nil
  end
end
