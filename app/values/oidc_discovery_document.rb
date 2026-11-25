# typed: false
# frozen_string_literal: true

module OidcDiscoveryDocument
  module_function

  def oauth_metadata_for(resource_type)
    for_resource_type(resource_type).except(
      :userinfo_endpoint, :end_session_endpoint, :backchannel_logout_supported,
      :backchannel_logout_session_supported, :subject_types_supported,
      :id_token_signing_alg_values_supported, :prompt_values_supported, :claims_supported,
    )
  end

  def for_resource_type(resource_type)
    issuer = OidcIssuer.for_resource_type(resource_type)

    {
      issuer: issuer,
      authorization_endpoint: OidcIssuer.authorization_endpoint(resource_type),
      pushed_authorization_request_endpoint: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
      require_pushed_authorization_requests: true,
      token_endpoint: OidcIssuer.token_endpoint(resource_type),
      introspection_endpoint: OidcIssuer.introspection_endpoint(resource_type),
      introspection_endpoint_auth_methods_supported: ["private_key_jwt"],
      userinfo_endpoint: OidcIssuer.userinfo_endpoint(resource_type),
      jwks_uri: OidcIssuer.jwks_uri(resource_type),
      revocation_endpoint: OidcIssuer.revocation_endpoint(resource_type),
      end_session_endpoint: OidcIssuer.end_session_endpoint(resource_type),
      backchannel_logout_supported: true,
      backchannel_logout_session_supported: true,
      response_types_supported: ["code"],
      response_modes_supported: ["query"],
      # RFC 9207. The authorization response carries `iss`; advertising it lets a
      # conforming client require the parameter and reject a response that omits it.
      authorization_response_iss_parameter_supported: true,
      grant_types_supported: %w(authorization_code refresh_token),
      subject_types_supported: ["public"],
      id_token_signing_alg_values_supported: JitSecurityJwtRegistry.supported_id_token_algorithms(resource_type),
      token_endpoint_auth_signing_alg_values_supported: OidcClientAssertionJwt::ACCEPTED_ALGORITHMS,
      dpop_signing_alg_values_supported: DpopProofVerifier::SUPPORTED_ALGORITHMS,
      token_endpoint_auth_methods_supported: ["private_key_jwt"],
      revocation_endpoint_auth_methods_supported: OidcClientRegistry.revocation_endpoint_auth_methods_for(
        resource_type,
      ),
      code_challenge_methods_supported: ["S256"],
      # Prompt Create 1.0 4.2 (D-148): from the same per-realm table the authorize resolver enforces.
      prompt_values_supported: OidcAuthorizationRequestMetadataValue.prompt_values_supported(resource_type),
      scopes_supported: %w(openid profile email),
      claims_supported: %w(sub iss aud exp iat auth_time nonce acr amr sid),
    }
  end
end
