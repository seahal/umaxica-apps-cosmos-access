# typed: false
# frozen_string_literal: true

require "json"

# Bounded Access -> Governance calls. The URL is derived only from the configured Base App origin.
class ClientAuthApiClient
  Result =
    Data.define(:status, :claims, :reason) do
      def verified? = status == :verified

      def unavailable? = status == :unavailable
    end

  API_PATH = "/api/v0/client-authentication-proof"
  ENROLLMENT_OPERATIONS = %w(
    settings_passkey_admission settings_passkey_candidate first_method_admission first_email_candidate
    first_totp_candidate settings_totp_admission settings_totp_candidate
    settings_email_admission settings_email_candidate
    settings_telephone_admission settings_telephone_candidate
  ).freeze
  OPEN_TIMEOUT = 1
  READ_TIMEOUT = 3
  MAXIMUM_RESPONSE_BYTES = 32_768

  def initialize(realm: :app, http: OutboundHttp::Connection,
                 response_jwks_client: BaseRelyingPartyJwksClient.new(surface: "app"))
    @realm = realm
    @http = http
    @response_jwks_client = response_jwks_client
  end

  public

  def call(operation:, attributes:)
    origin = JumpRtSurface.return_origin("BASE_APP")
    destination = URI.join("#{origin}/", API_PATH.delete_prefix("/"))
    url = destination.to_s
    request_id = SecureRandom.uuid
    token = ClientAuthApiRequestJwt.issue(operation:, attributes:, request_id:, realm: @realm)
    response = post_proof(url, token)
    unless response.success?
      status = (response.status == 400 && ENROLLMENT_OPERATIONS.include?(operation)) ? :invalid : :unavailable
      return refused(status, "http_status", destination, response.status)
    end
    return refused(:unavailable, "response_size", destination, response.status) if
      response.body.to_s.bytesize > MAXIMUM_RESPONSE_BYTES

    body = JSON.parse(response.body.to_s)
    return refused(:invalid, "response_shape", destination, response.status) unless
      body.is_a?(Hash) && body.keys == ["response_jwt"]

    verification = ClientAuthApiResponseVerifier.new(
      token: body.fetch("response_jwt"), operation:, request_id:, realm: @realm, jwks_client: response_jwks_client,
    ).call
    return refused(verification.status, verification.reason, destination, response.status) unless
      verification.verified?

    Result.new(status: :verified, claims: verification.claims, reason: nil)
  rescue JSON::ParserError, URI::InvalidURIError, KeyError, OutboundHttp::Connection::InsecureEndpointError,
         *OutboundHttp::Connection::NETWORK_ERRORS => e
    reason = e.is_a?(Faraday::TimeoutError) ? "timeout" : "request_failed"
    refused(:unavailable, reason, destination, response&.status, error_class: e.class.name)
  end

  private

  attr_reader :http, :response_jwks_client

  def post_proof(url, token)
    connection = http.build(url:, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT, require_https: true)
    connection.post(url) do |request|
      request.headers["Accept"] = "application/json"
      request.headers["Content-Type"] = "application/json"
      request.headers["Sec-Fetch-Site"] = "same-site"
      request.body = JSON.generate(request_jwt: token)
    end
  end

  def refused(status, reason, destination, http_status, error_class: nil)
    Rails.logger.info(
      JitLogEvent.format(
        "auth.client_proof.refused", reason:, destination: destination && "#{destination.host}:#{destination.port}",
                                     http_status:, error_class:,
      ),
    )
    Result.new(status:, claims: nil, reason:)
  end
end
