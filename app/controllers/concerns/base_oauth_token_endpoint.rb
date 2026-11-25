# typed: false
# frozen_string_literal: true

module BaseOauthTokenEndpoint
  extend ActiveSupport::Concern

  public

  def create
    result = ::OidcTokenExchangeCoordinator.call(**token_exchange_arguments)
    response.headers["DPoP-Nonce"] = result.dpop_nonce if result.dpop_nonce.present?
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"

    if result.success?
      render json: result.token_response, status: :ok
    else
      render json: { error: result.error, error_description: result.error_description },
             status: result.error.to_s.in?(
               %w(server_error
                  temporarily_unavailable),
             ) ? :service_unavailable : :bad_request
    end
  end

  private

  def render_token_counter_unavailable
    set_oauth_cache_headers
    Rails.logger.info(JitLogEvent.format("oidc.token.rate_limit_refused", reason: "counter_unavailable"))
    render json: { error: "temporarily_unavailable" }, status: :service_unavailable
  end

  def token_exchange_arguments
    {
      grant_type: params[:grant_type],
      code: params[:code],
      refresh_token: params[:refresh_token],
      redirect_uri: params[:redirect_uri],
      client_id: params[:client_id],
      client_secret: params[:client_secret],
      client_assertion_type: params[:client_assertion_type],
      client_assertion: params[:client_assertion],
      code_verifier: params[:code_verifier],
      scope: params[:scope],
      dpop_proof: request.headers["DPoP"],
      token_endpoint_uri: OidcIssuer.token_endpoint(oauth_token_resource_type),
      request_method: request.request_method,
      request_id: request.request_id,
      expected_resource_type: oauth_token_resource_type,
    }
  end

  def oauth_token_resource_type
    self.class.const_get(:OIDC_RESOURCE_TYPE, false)
  rescue NameError
    raise NameError, "#{self.class.name} must define OIDC_RESOURCE_TYPE"
  end
end
