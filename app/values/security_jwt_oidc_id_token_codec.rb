# typed: false
# frozen_string_literal: true

class SecurityJwtOidcIdTokenCodec
  JWT_ALGORITHM = JitSecurityJwtJwk::ALGORITHM
  SUPPORTED_ALGORITHMS = JitSecurityJwtJwk::SUPPORTED_ALGORITHMS
  TOKEN_TTL = SecurityTokenLifetimes::OIDC_ID_TOKEN_TTL
  TOKEN_TYPE = "id-token+jwt"

  class << self
    public

    def encode(payload, issuer_id:, algorithm: JWT_ALGORITHM)
      JitSecurityJwtKeyring.encode(payload, typ: TOKEN_TYPE, issuer_id: issuer_id, algorithm: algorithm)
    end

    def decode(id_token:, client_id:, resource_type:, jwt_issuer_id:, issuer:, algorithm: JWT_ALGORITHM,
               allow_expired: false)
      raise JWT::DecodeError, "unsupported expected ID Token algorithm" unless SUPPORTED_ALGORITHMS.include?(algorithm)

      header = JitSecurityJwtKeyring.parse_header(id_token)
      raise JWT::DecodeError, "invalid header" unless SUPPORTED_ALGORITHMS.include?(header["alg"])
      raise JWT::DecodeError, "invalid typ" unless header["typ"] == TOKEN_TYPE
      raise JWT::DecodeError, "ID Token algorithm does not match expectation" unless header["alg"] == algorithm

      client = OidcClientRegistry.find(client_id)
      raise JWT::DecodeError, "unknown client" unless client
      raise JWT::DecodeError, "client realm mismatch" unless
        OidcIssuer.resource_type_for_client(client) == OidcSubject.normalize_resource_type(resource_type)
      raise JWT::DecodeError, "ID Token algorithm does not match client registration" unless
        algorithm == client.id_token_signed_response_alg

      expected_surface_issuer_id = OidcIssuer.jwt_issuer_id_for_resource_type(resource_type)
      raise JWT::DecodeError, "issuer key realm mismatch" unless jwt_issuer_id == expected_surface_issuer_id

      signing_issuer_id = OidcIssuer.jwt_issuer_id_for_id_token(
        resource_type: resource_type,
        algorithm: algorithm,
      )
      public_key = JitSecurityJwtKeyring.public_key_for(
        header["kid"],
        issuer_id: signing_issuer_id,
      )
      raise JWT::DecodeError, "unknown kid" unless public_key

      payload, = JWT.decode(
        id_token,
        public_key,
        true,
        decode_options(
          algorithm: algorithm,
          client_id: client_id,
          resource_type: resource_type,
          issuer: issuer,
          allow_expired: allow_expired,
        ),
      )
      validate_identity_claims!(payload, client_id:, resource_type:)
      validate_authentication_claims!(payload)
      validate_nonce_claim!(payload)

      payload
    end

    def validate_identity_claims!(payload, client_id:, resource_type:)
      raise JWT::DecodeError, "invalid payload typ" unless payload["typ"] == TOKEN_TYPE
      raise JWT::DecodeError, "invalid act" unless payload["act"] == resource_type
      raise JWT::DecodeError, "invalid subject" if OidcSubject.public_id_from(
        payload["sub"], resource_type: resource_type,
      ).blank?
      raise JWT::DecodeError, "invalid audience" unless payload["aud"] == [client_id] &&
        (payload["azp"].nil? || payload["azp"] == client_id)
    end

    def validate_authentication_claims!(payload)
      raise JWT::DecodeError, "invalid sid" unless payload["sid"].is_a?(String) && payload["sid"].present?
      raise JWT::DecodeError, "invalid acr" unless payload["acr"].in?(%w(aal1 aal2))
      raise JWT::DecodeError, "invalid amr" unless valid_amr?(payload["amr"])
      raise JWT::DecodeError, "invalid authentication time" unless
        integer_authentication_times?(payload) && payload["auth_time"] <= payload["iat"]
    end

    def validate_nonce_claim!(payload)
      return unless payload.key?("nonce")
      raise JWT::DecodeError, "invalid nonce" unless payload["nonce"].is_a?(String) && payload["nonce"].present?
    end

    def valid_amr?(amr)
      amr.is_a?(Array) && amr.any? do |method|
        method.is_a?(String) && method.present?
      end
    end

    def integer_authentication_times?(payload)
      %w(iat exp nbf auth_time).all? { |claim| payload[claim].is_a?(Integer) } &&
        payload["iat"] <= payload["exp"] && payload["nbf"] <= payload["exp"]
    end

    def build_payload(resource_type:, client:, nonce:, issued_at:, expires_at:, acr:, amr:, issuer:, subject:, sid:,
                      auth_time:, step_up_until:, step_up: false)
      issued_at = normalize_time!(issued_at)
      expires_at = normalize_time!(expires_at)
      raise ArgumentError, "invalid id token time ordering" if issued_at > expires_at

      raise ArgumentError, "sid is required" if sid.blank?

      accepted_acr = step_up ? [OidcAuthorizeRequestResolver::STEP_UP_ACR] : %w(aal1 aal2)
      raise ArgumentError, "acr is required" unless accepted_acr.include?(acr)
      raise ArgumentError, "amr is required" unless Array(amr).any? { |method| method.is_a?(String) && method.present? }
      raise ArgumentError, "auth_time is required" if auth_time.blank?

      token_resource_type = OidcSubject.normalize_resource_type(resource_type)
      raise ArgumentError, "subject does not match the OP realm" if
        OidcSubject.public_id_from(subject, resource_type: token_resource_type).blank?

      {
        "iss" => issuer.presence || OidcIssuer.for_client(client),
        "sub" => subject,
        "aud" => [client.client_id],
        "exp" => expires_at.to_i,
        "iat" => issued_at.to_i,
        "nbf" => issued_at.to_i,
        "jti" => JitSecurityJwtJtiGenerator.generate,
        "typ" => TOKEN_TYPE,
        "act" => token_resource_type,
        "sid" => sid,
        "acr" => acr,
      }.tap do |claims|
        claims["nonce"] = nonce if nonce.present?
        claims["amr"] = Array(amr).map(&:to_s)
        claims["auth_time"] = Integer(auth_time.to_i)
        claims["step_up_until"] = Integer(step_up_until.to_i) if step_up_until.present?
      end
    end

    delegate :resource_type_for_client, to: OidcIssuer

    def decode_options(algorithm:, client_id:, resource_type:, issuer:, allow_expired:)
      {
        algorithms: [algorithm],
        required_claims: %w(iss aud exp iat nbf sub sid jti typ act acr amr auth_time),
        leeway: AuthenticationJwtConfiguration.leeway_seconds,
        verify_iat: { leeway: AuthenticationJwtConfiguration.leeway_seconds },
        verify_expiration: !allow_expired,
        verify_not_before: true,
        verify_iss: true,
        iss: issuer.presence || OidcIssuer.for_resource_type(resource_type),
        verify_aud: true,
        aud: client_id,
      }
    end

    def normalize_time!(value)
      case value
      when Time, ActiveSupport::TimeWithZone
        value.utc
      else
        Time.at(value.to_i).utc
      end
    end
  end

  private_class_method :validate_identity_claims!, :validate_authentication_claims!, :valid_amr?,
                       :validate_nonce_claim!, :integer_authentication_times?
end
