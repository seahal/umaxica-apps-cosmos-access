# frozen_string_literal: true

module Visa
  class IntrospectionsController < ActionController::API
    include ActionController::MimeResponds
    include ::RateLimit
    include ::FqdnAvailabilityGate
    include ::DefaultNoStore
    include ::OidcOpEndpoint

    AUTHENTICATION_MODE = :open
    MAX_FORM_FIELDS = 24

    prepend_before_action :enforce_fqdn_availability!
    prepend_before_action :apply_default_no_store
    before_action :skip_oauth_session!
    before_action :set_oauth_cache_headers
    rate_limit(
      to: 10,
      within: 1.minute,
      by: -> { request.remote_ip },
      name: "token_introspection_ip",
      store: required_rate_limit_store,
      only: :create,
      with: -> { render_rate_limited(retry_after: 60) },
    )

    rescue_from ActionController::BadRequest, ActionDispatch::Http::Parameters::ParseError,
                with: :render_invalid_request
    rescue_from RateLimit::CounterUnavailable, OidcTokenIntrospectionQuery::Unavailable,
                ActiveRecord::ActiveRecordError, PG::Error,
                with: :render_dependency_unavailable

    public

    def create
      body = introspection_form
      return render_invalid_request unless body

      client = authenticate_client(body)
      return render json: { error: "invalid_client" }, status: :unauthorized unless client

      token = body["token"]
      return render_invalid_request if token.nil?

      render json: OidcTokenIntrospectionQuery.new(client:, resource_type:).call(token:)
    end

    private

    def introspection_form
      return if request.query_string.present?

      raw_body = request.get_header(RequestBodySizeLimit::OAUTH_INTROSPECTION_RAW_BODY_HEADER)
      return unless raw_body.is_a?(String)

      fields = URI.decode_www_form(raw_body)
      return if fields.size > MAX_FORM_FIELDS

      form = fields.to_h
      form if fields.size == form.size
    rescue ArgumentError
      nil
    end

    def authenticate_client(body)
      return if body.key?("client_secret") || request.headers["Authorization"].present?
      return unless body["client_assertion_type"] == OidcClientAssertionJwt::ASSERTION_TYPE

      client_id = body["client_id"]
      assertion = body["client_assertion"]
      return unless client_id.is_a?(String) && client_id.bytesize.between?(1, 64)

      client = OidcClientRegistry.find(client_id)
      return unless client && OidcIssuer.resource_type_for_client(client) == resource_type
      return unless assertion.is_a?(String) && assertion.bytesize.between?(1, 8192)

      verified = OidcClientRegistry.verify_client_assertion(
        client_id, assertion, token_url: OidcIssuer.introspection_endpoint(resource_type),
      )
      verified.client if verified.authenticated? && verified.step_up_claims_state == :none
    end

    def render_invalid_request
      render json: { error: "invalid_request" }, status: :bad_request
    end

    def render_dependency_unavailable(error)
      Rails.logger.warn(JitLogEvent.format("oidc.introspection.unavailable", error_class: error.class.name))
      render json: { error: "temporarily_unavailable" }, status: :service_unavailable
    end
  end
end
