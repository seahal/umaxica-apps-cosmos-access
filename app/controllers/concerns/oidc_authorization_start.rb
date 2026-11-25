# typed: false
# frozen_string_literal: true

# Refuses direct authorization while preserving protocol errors for trusted callback targets.
module OidcAuthorizationStart
  extend ActiveSupport::Concern

  private

  def refuse_direct_authorization!
    validate_authorization_start_parameters!
    response_type = authorize_params[:response_type]
    if response_type.present? && response_type != "code"
      return reject_unsupported_authorization_response!
    end

    validate_authorization_request!
    if @validated_authorization_request.step_up_requested
      raise OidcAuthorizeRequestResolver::UnmetAuthenticationRequirements,
            "requested authentication class is not available"
    end
    render_invalid_authorization_request!("pushed authorization request is required")
  rescue OidcAuthorizeRequestResolver::UnsupportedPrompt => e
    render_unsupported_prompt!(e)
  rescue OidcAuthorizeRequestResolver::RequestError => e
    return redirect_unsupported_response_type! if e.error == "unsupported_response_type"

    redirect_authorization_request_error!(e)
  rescue BaseAuthAdmissionCoordinator::Denied
    render_invalid_authorization_request!
  rescue ArgumentError, OidcClientRegistry::ClientNotFound, OidcClientRegistry::InvalidRedirectUri => e
    render json: { error: "invalid_request", error_description: e.message }, status: :bad_request
  rescue Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError => e
    render_authorization_backend_failure!(e)
  rescue ActiveRecord::RecordNotFound => e
    Rails.logger.info(
      JitLogEvent.format(
        "oidc.authorize.invalid_request", surface: authorization_surface,
                                          error_class: e.class.name, request_id: request.request_id,
      ),
    )
    render_invalid_authorization_request!
  end

  def validate_authorization_start_parameters!
    raise ActionController::RoutingError, "authorization route does not match its Visa realm" unless
      request.path == authorization_route_path
    raise ArgumentError, "HEAD is not accepted at authorization start" if request.head?

    forbidden = %w(
      result result_ref transaction_ref cancellation_ref switch_handoff continuation
      step_up_result_ref step_up_cancellation_ref step_up_ticket_ref step_up_context_ref restart_of
    )
    raise ArgumentError, "continuation parameters are not accepted at authorization start" if
      forbidden.any? { |key| params.key?(key) }
  end

  def validate_authorization_request!
    @validated_authorization_request = OidcAuthorizeRequestResolver.call(
      params: authorize_params,
      duplicate_parameters: authorization_duplicate_parameters,
      resource: authorization_resource_for_validation,
      resource_type: authorization_resource_type,
    )
  end

  def authorize_params
    keys = OidcAuthorizeRequestResolver::PARAMETER_NAMES
    params.slice(*keys).permit(*keys)
  end

  def render_invalid_authorization_request!(description = "invalid authorization request")
    render json: { error: "invalid_request", error_description: description }, status: :bad_request
  end

  def reject_unsupported_authorization_response!
    duplicates = authorization_duplicate_parameters
    return render_unsupported_response_type! if duplicates.any?

    OidcAuthorizeRequestResolver.new(
      params: authorize_params, resource: nil, resource_type: authorization_resource_type,
    ).validate_target!
    redirect_unsupported_response_type!
  rescue OidcClientRegistry::ClientNotFound, OidcClientRegistry::InvalidRedirectUri, ArgumentError
    render_unsupported_response_type!
  end

  def render_sign_in_authority_unavailable!
    render json: {
      error: "temporarily_unavailable", error_description: "Sign-in authority is unavailable",
    }, status: :service_unavailable
  end

  def render_authorization_backend_failure!(error)
    Rails.logger.error(
      JitLogEvent.format(
        "oidc.authorize.backend_failure", surface: authorization_surface,
                                          error_class: error.class.name, request_id: request.request_id,
      ),
    )
    render json: {
      error: "temporarily_unavailable", error_description: I18n.t("errors.rate_limit.backend_unavailable"),
    }, status: :service_unavailable
  end

  def authorization_resource_for_validation
    resource = authorization_resource
    return if resource.nil?
    return resource if resource.is_a?(authorization_resource_class)

    raise TypeError, "authorization session resource does not match its realm"
  end

  def authorization_route_path
    raise NotImplementedError, "authorization_route_path must be implemented by the Visa realm controller"
  end

  def authorization_surface
    raise NotImplementedError, "authorization_surface must be implemented by the Visa realm controller"
  end

  def authorization_resource
    raise NotImplementedError, "authorization_resource must be implemented by the Visa realm controller"
  end

  def authorization_resource_class
    raise NotImplementedError, "authorization_resource_class must be implemented by the Visa realm controller"
  end

  def authorization_resource_type
    raise NotImplementedError, "authorization_resource_type must be implemented by the Visa realm controller"
  end
end
