# typed: false
# frozen_string_literal: true

class OidcIdTokenIssuer < ApplicationService
  TOKEN_TTL = SecurityJwtOidcIdTokenCodec::TOKEN_TTL
  TOKEN_TYPE = SecurityJwtOidcIdTokenCodec::TOKEN_TYPE

  def initialize(resource_type:, client:, nonce:, issued_at: Time.current.utc, expires_at: nil, acr: nil, amr: nil,
                 jwt_issuer_id: nil, issuer: nil, subject: nil, sid: nil, auth_time: nil, step_up_until: nil,
                 authentication_epoch: nil, step_up: false)
    super()
    @resource_type = resource_type
    @client = client
    @nonce = nonce
    @issued_at = issued_at.utc
    @expires_at = (expires_at || (@issued_at + TOKEN_TTL)).utc
    @acr = acr
    @amr = amr
    @jwt_issuer_id = jwt_issuer_id
    @issuer = issuer
    @subject = subject
    @sid = sid
    @auth_time = auth_time
    @authentication_epoch = authentication_epoch
    @step_up_until = step_up_until
    @step_up = step_up
  end

  public

  def call
    raise ArgumentError, "invalid id token time ordering" if issued_at > expires_at

    SecurityJwtOidcIdTokenCodec.encode(
      payload,
      issuer_id: resolved_jwt_issuer_id,
      algorithm: client.id_token_signed_response_alg,
    )
  end

  private

  attr_reader :resource_type, :client, :nonce, :issued_at, :expires_at, :acr, :amr, :jwt_issuer_id,
              :issuer, :subject, :sid, :auth_time, :step_up_until

  def payload
    SecurityJwtOidcIdTokenCodec.build_payload(
      resource_type: resource_type,
      client: client,
      nonce: nonce,
      issued_at: issued_at,
      expires_at: expires_at,
      acr: acr,
      amr: amr,
      issuer: issuer,
      subject: subject,
      sid: sid,
      auth_time: auth_time,
      step_up_until: step_up_until,
      step_up: @step_up,
    ).tap do |claims|
      claims["authentication_epoch"] = @authentication_epoch unless @authentication_epoch.nil?
    end
  end

  def resolved_jwt_issuer_id
    expected_issuer_id = OidcIssuer.jwt_issuer_id_for_id_token(
      resource_type: resource_type,
      algorithm: client.id_token_signed_response_alg,
    )
    if jwt_issuer_id.present? && jwt_issuer_id != expected_issuer_id
      raise ArgumentError, "ID Token issuer key does not match the registered client algorithm"
    end

    expected_issuer_id
  end
end
