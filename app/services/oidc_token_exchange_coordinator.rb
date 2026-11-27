# typed: false
# frozen_string_literal: true

require "jwt"

class OidcTokenExchangeCoordinator < ApplicationService
  class TokenIssuanceError < StandardError; end

  OIDC_SCOPE_STRING_PATTERN = /\A[\x21\x23-\x5B\x5D-\x7E]+(?: [\x21\x23-\x5B\x5D-\x7E]+)*\z/.freeze
  TRANSIENT_DATABASE_ERRORS = [
    ActiveRecord::ConnectionNotEstablished,
    ActiveRecord::ConnectionTimeoutError,
    ActiveRecord::StatementInvalid,
    ActiveRecord::Deadlocked,
    ActiveRecord::SerializationFailure,
    ActiveRecord::LockWaitTimeout,
    ActiveRecord::StatementTimeout,
    ActiveRecord::QueryCanceled,
    ActiveRecord::AdapterTimeout,
  ].freeze

  Result =
    Data.define(
      :success, :token_response, :error, :error_description, :access_expires_at, :refresh_expires_at, :dpop_nonce,
    ) do
      def success? = success
    end

  def initialize(grant_type:, code: nil, refresh_token: nil, redirect_uri: nil, client_id: nil, client_secret: nil,
                 code_verifier: nil, scope: nil,
                 client_assertion_type: nil, client_assertion: nil,
                 dpop_proof: nil, token_endpoint_uri: nil, request_method: "POST",
                 expected_resource_type:, request_id: nil)
    super()
    @grant_type = grant_type
    @request_id = request_id
    @code = code
    @refresh_token = refresh_token
    @scope = scope
    @redirect_uri = redirect_uri
    @client_id = client_id
    @code_verifier = code_verifier
    @client_secret = client_secret
    @client_assertion_type = client_assertion_type
    @client_assertion = client_assertion
    @dpop_proof = dpop_proof
    @token_endpoint_uri = token_endpoint_uri
    @request_method = request_method
    @expected_resource_type = expected_resource_type
  end

  public

  def call
    return failure(
      "invalid_request", "grant_type must be 'authorization_code' or 'refresh_token'",
    ) unless valid_grant_type?
    return failure("invalid_request", "token endpoint realm is required") unless expected_realm_configured?

    # RFC 9449 section 8: a nonce challenge asks the client to retry with the same request, so it is
    # answered before the client assertion jti is consumed
    # (adr/dpop-nonce-challenge-before-client-assertion.md).
    if grant_type == "refresh_token"
      challenge = refresh_dpop_nonce_challenge
      return challenge if challenge
    end
    return refuse_client_authentication unless authenticated_client?

    if grant_type == "refresh_token"
      return failure("invalid_client", "OAuth refresh requires private_key_jwt") unless
        authenticated_client_config.private_key_jwt_client?

      exchange_refresh_token!
    else
      exchange_authorization_code!
    end
  rescue AuthenticationContextValue::UnknownContextError
    failure("invalid_grant", "session authentication context is invalid")
  rescue TokenIssuanceError => e
    Rails.logger.error("[OidcTokenExchangeCoordinator] token issuance failed: #{e.class}")
    failure("server_error", "token issuance failed")
  rescue RpSession::IssuanceRejected
    failure("invalid_grant", "RP Session is no longer active")
  rescue *TRANSIENT_DATABASE_ERRORS => e
    temporarily_unavailable(e, operation: "token exchange")
  end

  private

  attr_reader :grant_type, :code, :refresh_token, :redirect_uri, :client_id, :code_verifier,
              :scope, :client_secret, :client_assertion_type,
              :client_assertion, :dpop_proof, :token_endpoint_uri, :request_method, :expected_resource_type

  def valid_grant_type?
    %w(authorization_code refresh_token).include?(grant_type)
  end

  def refuse_client_authentication
    if grant_type == "authorization_code"
      AuthenticationSecurityEventEmitter.emit(
        "authorization.failure", reason: "client_authentication_failed", request_id: @request_id,
                                 resource_type: expected_resource_type,
      )
    end
    failure("invalid_client", "OIDC client authentication failed")
  end

  def authenticated_client?
    @authenticated_client = nil
    @client_assertion_verification = nil

    assertion_client_id = client_id.nil? ? unverified_client_assertion_subject : client_id
    return false unless assertion_client_id.is_a?(String) && assertion_client_id.present?

    client = OidcClientRegistry.find(assertion_client_id)
    return false unless client&.resource_type == expected_resource_type
    return false unless client.registered_token_endpoint_auth_method == "private_key_jwt"
    return false if client_secret.present?
    return false unless authenticated_client_assertion?(assertion_client_id)

    @client_id = assertion_client_id
    true
  end

  def authenticated_client_assertion?(assertion_client_id)
    return false unless client_assertion_type == OidcClientAssertionJwt::ASSERTION_TYPE
    return false if token_endpoint_uri.blank?
    return false if client_assertion.blank?

    @client_assertion_verification = OidcClientRegistry.verify_client_assertion(
      assertion_client_id,
      client_assertion,
      token_url: token_endpoint_uri,
    )
    return false unless @client_assertion_verification.authenticated?

    @authenticated_client = @client_assertion_verification.client
    true
  end

  def unverified_client_assertion_subject
    return unless client_assertion.is_a?(String) && client_assertion.present?

    payload, = JWT.decode(client_assertion, nil, false)
    return unless payload.is_a?(Hash)

    subject = payload["sub"]
    subject if subject.is_a?(String) && subject.present?
  rescue JWT::DecodeError, ArgumentError
    nil
  end

  def exchange_refresh_token!
    return failure("invalid_request", "step-up assertion claims require an authorization code") if
      step_up_assertion_claims_present?
    return failure("invalid_grant", "refresh_token is required") if refresh_token.blank?

    resolved = resolve_refresh_usage
    return failure("invalid_grant", "refresh token not found") unless resolved

    usage = resolved.usage
    return failure("invalid_grant", "refresh token is not bound to this client") unless
      usage.oidc_client_id == client_id

    resource_type = resource_type_for_usage(usage)
    return failure("invalid_grant", "refresh token realm mismatch") unless expected_realm_matches?(resource_type)

    client = authenticated_client_config
    return failure("invalid_grant", "refresh token resource mismatch") unless
      OidcIssuer.resource_type_for_client(client) == resource_type

    return failure("invalid_grant", "refresh token session is not active") unless
      refresh_session_usable?(usage)

    return failure("temporarily_unavailable", "Governance operator capability lookup is unavailable") if
      client.required_operator_capability.present?

    auth_time = parse_time(usage.oidc_auth_time)
    return failure("invalid_grant", "refresh token authentication time missing") unless auth_time

    scope_failure = refresh_scope_failure(client, usage)
    return scope_failure if scope_failure

    dpop_jkt = validate_refresh_dpop_proof(resource_type)
    return dpop_jkt if dpop_jkt.is_a?(Result)

    refreshed = issue_refresh_response(
      client: client,
      auth_time: auth_time,
      resource_type: resource_type,
      dpop_jkt: dpop_jkt,
    )
    return refresh_issuance_failure(refreshed) unless refreshed.success?

    Result.new(
      success: true,
      token_response: refreshed.token_response,
      error: nil,
      error_description: nil,
      access_expires_at: refreshed.access_expires_at,
      refresh_expires_at: refreshed.refresh_expires_at,
      dpop_nonce: nil,
    )
  rescue *TRANSIENT_DATABASE_ERRORS => e
    temporarily_unavailable(e, operation: "refresh token exchange")
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    Rails.logger.error("[OidcTokenExchangeCoordinator] refresh issuance failed: #{e.class}")
    failure("server_error", "refresh token issuance failed")
  end

  def exchange_authorization_code!
    return failure("unauthorized_client", "client is not enabled for authorization-code exchange") unless
      OidcAuthorizationCodeRedemptionService.enabled_client?(
        client: authenticated_client_config, client_id:, resource_type: expected_resource_type,
      )
    return failure("invalid_request", "authorization-code exchange does not accept step-up assertions") if
      step_up_assertion_claims_present?

    OidcAuthorizationCodeRedemptionService.call(
      code: code,
      redirect_uri: redirect_uri,
      client_id: client_id,
      code_verifier: code_verifier,
      client: authenticated_client_config,
      dpop_proof: dpop_proof,
      token_endpoint_uri: token_endpoint_uri,
      request_method: request_method,
      expected_resource_type: expected_resource_type,
      request_id: @request_id,
    )
  end

  def resource_type_for_usage(usage)
    case usage
    when OpAppGrant then "client"
    when OpOrgGrant then "operator"
    end
  end

  def refresh_session_usable?(usage)
    root = usage.parent_token
    device = usage.parent_device_session
    return false unless root&.active_status? && device&.usable? && device.subject_public_id.present?

    root.strict_authentication_context_value
    true
  end

  def resolve_refresh_usage
    OidcRefreshTokenIssuer.resolve(
      refresh_token: refresh_token,
      resource_type: expected_resource_type,
    )
  end

  def issue_refresh_response(client:, auth_time:, resource_type:, dpop_jkt:)
    OidcRefreshTokenIssuer.call(
      refresh_token: refresh_token,
      client_id: client_id,
      resource_type: resource_type,
      dpop_jkt: dpop_jkt,
      scope_resolver: ->(locked_usage) { refresh_scope_tokens(client, locked_usage.oidc_scope, scope) },
      response_builder: lambda do |usage:, refresh_token:, now:, scope_tokens:|
        locked_root_token = usage.parent_token
        principal_public_id = usage.parent_device_session.subject_public_id
        result = issue_refreshed_token_result(
          usage: usage,
          principal_public_id: principal_public_id,
          client: client,
          root_token: locked_root_token,
          refresh_plain: refresh_token,
          dpop_jkt: dpop_jkt,
          auth_time: auth_time,
          resource_type: resource_type,
          scopes: scope_tokens,
          now: now,
        )
        raise TokenIssuanceError, "refreshed token response could not be built" unless result.success?

        result.token_response
      end,
    )
  end

  def refresh_issuance_failure(refreshed)
    case refreshed.reason
    when :client_mismatch, :inactive_token, :invalid_digest, :invalid_format
      failure("invalid_grant", "refresh token is invalid or inactive")
    when :invalid_dpop_proof
      failure("invalid_dpop_proof", "DPoP proof is not bound to this refresh token")
    when :invalid_scope
      failure("invalid_scope", "requested scope is invalid")
    else
      failure("server_error", "refresh token issuance failed")
    end
  end

  def valid_refresh_scopes?(client, scopes)
    scopes.include?("openid") && (scopes - client.allowed_scopes).empty?
  end

  def requested_refresh_scopes(client, requested_scope, stored_scopes)
    return unless valid_scope_string?(requested_scope)

    requested_scopes = requested_scope.split
    return unless valid_refresh_scopes?(client, requested_scopes)
    return unless (requested_scopes - stored_scopes).empty?

    requested_scopes
  end

  def refresh_scope_tokens(client, stored_scope, requested_scope)
    return unless valid_scope_string?(stored_scope)

    stored_scopes = stored_scope.split
    return unless valid_refresh_scopes?(client, stored_scopes)
    return stored_scopes if requested_scope.nil?

    requested_refresh_scopes(client, requested_scope, stored_scopes)
  end

  def refresh_scope_failure(client, usage)
    stored_scopes = usage.oidc_scope.to_s.split
    return failure("invalid_grant", "refresh token scope is invalid") unless
      valid_scope_string?(usage.oidc_scope) && valid_refresh_scopes?(client, stored_scopes)
    return if refresh_scope_tokens(client, usage.oidc_scope, scope)

    failure(scope.nil? ? "invalid_grant" : "invalid_scope", "requested scope is invalid")
  end

  def valid_scope_string?(value)
    value.is_a?(String) && OIDC_SCOPE_STRING_PATTERN.match?(value)
  end

  def temporarily_unavailable(error, operation:)
    Rails.logger.error("[OidcTokenExchangeCoordinator] #{operation} database failure: #{error.class}")
    failure("temporarily_unavailable", "token service is temporarily unavailable")
  end

  def authenticated_client_config
    @authenticated_client || raise(ArgumentError, "authenticated OIDC client is unavailable")
  end

  def step_up_assertion_claims_present?
    @client_assertion_verification&.step_up_claims_present? || false
  end

  # Reads the proof without recording its jti or spending its nonce; every other proof failure is
  # left to validate_refresh_dpop_proof after client authentication, as before.
  def refresh_dpop_nonce_challenge
    return if dpop_proof.blank?

    result = DpopProofVerifier.new(
      proof_jwt: dpop_proof, request_method: request_method, request_uri: token_endpoint_uri.to_s,
      resource_type: expected_resource_type, record_jti: false, consume_nonce: false,
    ).call
    return unless result.error == "nonce_invalid" && result.jkt.present?

    nonce = DpopNonceService.generate(
      resource_type: expected_resource_type, jkt: result.jkt, htm: request_method, htu: token_endpoint_uri,
    )
    failure("use_dpop_nonce", "a fresh DPoP nonce is required", dpop_nonce: nonce)
  end

  def validate_refresh_dpop_proof(resource_type)
    return failure("invalid_dpop_proof", "DPoP proof is required") if dpop_proof.blank?

    result = DpopProofVerifier.new(
      proof_jwt: dpop_proof,
      request_method: request_method,
      request_uri: token_endpoint_uri.to_s,
      resource_type: resource_type,
    ).call
    if result.error == "nonce_invalid"
      return failure("invalid_dpop_proof", "DPoP proof is invalid") if result.jkt.blank?

      nonce = DpopNonceService.generate(
        resource_type: resource_type, jkt: result.jkt, htm: request_method, htu: token_endpoint_uri,
      )
      return failure("use_dpop_nonce", "a fresh DPoP nonce is required", dpop_nonce: nonce)
    end
    return failure("invalid_dpop_proof", "DPoP proof invalid: #{result.error}") unless result.valid?

    result.jkt
  end

  def parse_time(value)
    return nil if value.blank?
    return value if value.is_a?(Time) || value.is_a?(ActiveSupport::TimeWithZone)

    Time.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end

  def issue_refreshed_token_result(usage:, principal_public_id:, client:, root_token:, refresh_plain:, dpop_jkt:,
                                   auth_time:, resource_type:, scopes:, now:)
    client = client_for_resource_type(client, resource_type)
    issuer = OidcIssuer.for_resource_type(resource_type)
    subject = principal_public_id.to_s
    access_expires_at = [session_token_expiry(now, root_token), usage.active_until(now)].min
    amr = parse_stored_amr(usage.oidc_amr)
    usage.record_access_token_expiry!(access_expires_at, now: now)
    access_token = refreshed_access_token(
      usage:, root_token:, dpop_jkt:, auth_time:, resource_type:, client:, issuer:, subject:,
      scopes:, amr:, access_expires_at:,
    )
    id_token =
      refreshed_id_token(
        usage:, root_token:, auth_time:, resource_type:, client:, issuer:, subject:, scopes:, amr:, now:,
      )
    raise TokenIssuanceError, "required token output is blank" if access_token.blank? || refresh_plain.blank? ||
      (scopes.include?("openid") && id_token.blank?)

    Result.new(
      success: true,
      token_response: {
        access_token: access_token,
        token_type: "DPoP",
        expires_in: [(access_expires_at - now).to_i, 0].max,
        refresh_token: refresh_plain,
        refresh_token_expires_in: [(usage.refresh_token_expires_at - now).to_i, 0].max,
        id_token: id_token,
      }.compact,
      error: nil,
      error_description: nil,
      access_expires_at: access_expires_at,
      refresh_expires_at: usage.refresh_token_expires_at,
      dpop_nonce: nil,
    )
  end

  def refreshed_access_token(usage:, root_token:, dpop_jkt:, auth_time:, resource_type:, client:, issuer:,
                             subject:, scopes:, amr:, access_expires_at:)
    AuthenticationTokenService.encode(
      nil,
      host: OidcIssuer.host_for_resource_type(resource_type),
      session_public_id: root_token.public_id,
      base_session_public_id: root_token.public_id,
      oidc_sid: usage.public_id,
      oidc_jti: SecureRandom.uuid,
      resource_type: resource_type,
      expires_at: access_expires_at,
      scopes: scopes,
      acr: usage.oidc_acr,
      amr: amr,
      dpop_jkt: dpop_jkt,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
      issuer: issuer,
      audiences: [client.aud],
      subject: subject,
      auth_time: auth_time,
      client_id: client.client_id,
      authentication_context: root_token.strict_authentication_context_value.to_s,
    )
  end

  def refreshed_id_token(
    usage:, root_token:, auth_time:, resource_type:, client:, issuer:, subject:, scopes:, amr:, now:
  )
    return unless scopes.include?("openid")

    OidcIdTokenIssuer.call(
      resource_type: resource_type,
      client: client,
      nonce: usage.oidc_nonce,
      issued_at: now,
      expires_at: SessionAbsoluteExpiryValue.cap(
        proposed_expiry: now + OidcIdTokenIssuer::TOKEN_TTL,
        absolute_expiry: root_token.absolute_session_expiry,
      ),
      acr: usage.oidc_acr,
      amr: amr,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_id_token(
        resource_type: resource_type,
        algorithm: client.id_token_signed_response_alg,
      ),
      issuer: issuer,
      subject: subject,
      sid: usage.public_id,
      auth_time: auth_time,
    )
  end

  def parse_stored_amr(value)
    return [] if value.blank?

    parsed = JSON.parse(value.to_s)
    parsed.is_a?(Array) ? parsed.map(&:to_s) : []
  rescue JSON::ParserError
    []
  end

  def session_token_expiry(now, root_token)
    SessionAbsoluteExpiryValue.cap(
      proposed_expiry: now + SecurityTokenLifetimes::AUTH_ACCESS_JWT_TTL,
      absolute_expiry: root_token.absolute_session_expiry,
    )
  end

  def client_for_resource_type(client, resource_type)
    OidcClientRegistry::ClientConfiguration.new(
      client_id: client.client_id,
      client_secret: client.client_secret,
      redirect_uris: client.redirect_uris,
      redirect_uris_by_realm: client.redirect_uris_by_realm,
      post_logout_redirect_uris: client.post_logout_redirect_uris,
      aud: client.aud,
      resource_type: resource_type,
      name: client.name,
      domains: client.domains,
      allowed_scopes: client.allowed_scopes,
      registered_token_endpoint_auth_method: client.registered_token_endpoint_auth_method,
      metadata_token_endpoint_auth_method: client.metadata_token_endpoint_auth_method,
      jwt_namespace: client.jwt_namespace,
      required_operator_capability: client.required_operator_capability,
      authorization_response_type: client.authorization_response_type,
      id_token_signed_response_alg: client.id_token_signed_response_alg,
    )
  end

  def failure(error, description, dpop_nonce: nil)
    Result.new(
      success: false,
      token_response: nil,
      error: error,
      error_description: description,
      access_expires_at: nil,
      refresh_expires_at: nil,
      dpop_nonce: dpop_nonce,
    )
  end

  def expected_realm_matches?(actual_resource_type)
    expected_realm_configured? &&
      actual_resource_type.to_s == expected_resource_type.to_s
  end

  def expected_realm_configured?
    %w(client operator).include?(expected_resource_type.to_s)
  end
end
