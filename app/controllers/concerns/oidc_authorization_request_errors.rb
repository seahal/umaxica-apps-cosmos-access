# typed: false
# frozen_string_literal: true

# Shared delivery for errors after the client and its exact redirect URI are trusted.
module OidcAuthorizationRequestErrors
  extend ActiveSupport::Concern

  private

  def authorization_duplicate_parameters
    pairs = URI.decode_www_form(request.query_string)
    if request.post? && request.form_data?
      form_pairs = request.request_parameters_list
      raise ActionController::BadRequest, "authorization form field names are unavailable" if form_pairs.nil?

      pairs.concat(form_pairs.to_a)
    end

    pairs.map(&:first).tally.filter_map do |name, count|
      name if count > 1 && OidcAuthorizeRequestResolver::PARAMETER_NAMES.include?(name)
    end
  end

  def redirect_authorization_request_error!(error)
    url = OidcAuthorizeCoordinator.error_redirect_url(
      redirect_uri: authorize_params[:redirect_uri].to_s,
      resource_type: authorization_resource_type,
      error: error.error,
      state: authorize_params[:state],
    )
    redirect_to_same_origin_or_jump_url(url)
  end

  # Only called after validating the client and its exact redirect URI for this realm.
  def redirect_unsupported_response_type!
    mode = authorize_params[:response_mode]
    mode ||= (authorize_params[:response_type] == "code") ? "query" : "fragment"
    return render_unsupported_response_type! unless %w(query fragment).include?(mode)

    target = URI.parse(authorize_params.fetch(:redirect_uri))
    values = { error: "unsupported_response_type", iss: OidcIssuer.for_resource_type(authorization_resource_type) }
    values[:state] = authorize_params[:state] if authorize_params.key?(:state)
    encoded = URI.encode_www_form(values)
    if mode == "query"
      target.query = [target.query, encoded].compact.join("&")
    else
      target.fragment = encoded
    end

    redirect_to(target.to_s, status: :found, allow_other_host: true)
  end

  def render_unsupported_response_type!
    render plain: "unsupported_response_type", status: :bad_request
  end

  def render_unsupported_prompt!(error)
    render json: { error: "invalid_request", error_description: "prompt: #{error.message}" }, status: :bad_request
  end
end
