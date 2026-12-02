# frozen_string_literal: true

module BaseSignInRequests
  extend ActiveSupport::Concern

  private

  def set_sign_in_request_binding!
    location = "#{request.base_url}#{request.path}"
    valid_client = OidcClientRegistry.authenticate_assertion(
      base_sign_in_client_id, request.headers["X-Client-Assertion"].to_s, token_url: location,
    )
    unless valid_client
      render json: { error: "invalid_client" }, status: :unauthorized
      return
    end

    proof = DpopProofVerifier.new(
      proof_jwt: request.headers["DPoP"], request_method: request.request_method,
      request_uri: location, resource_type: base_sign_in_resource_type, record_jti: true,
    ).call
    if proof.valid?
      @base_sign_in_sender = proof.jkt
    else
      render json: { error: "invalid_dpop_proof" }, status: :unauthorized
    end
  end

  def reservation_writer
    BaseSignInReservationWriter.new(realm: base_sign_in_realm)
  end

  def render_base_sign_in_invalid_request
    render json: { error: "invalid_request" }, status: :bad_request
  end

  def render_base_sign_in_refused
    render json: { error: "invalid_grant" }, status: :conflict
  end

  def render_base_sign_in_unavailable
    render json: { error: "temporarily_unavailable" }, status: :service_unavailable
  end

  def reservation_ref
    params.expect(:reservation)
  end

  def completion_ref
    params.expect(:completion)
  end

  def reservation_revision
    raw = params.expect(:revision)
    raise ActionController::BadRequest unless raw.is_a?(Integer) && raw >= 0

    raw
  end
end
