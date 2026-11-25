# typed: false
# frozen_string_literal: true

require "uri"

# HTTP contract shared by Visa's App and Org PAR endpoints. The including
# controller must define pushed_authorization_request_surface and
# pushed_authorization_request_resource_type.
module BaseOauthPushedAuthorizationRequestEndpoint
  extend ActiveSupport::Concern

  MAX_BODY_BYTES = 32 * 1024
  MAX_FORM_FIELDS = 24
  MAX_ASSERTION_BYTES = 8 * 1024
  MAX_OTHER_FIELD_BYTES = 2 * 1024

  public

  def create
    result = OidcPushedAuthorizationRequestCoordinator.call(
      surface: pushed_authorization_request_surface,
      fields: @pushed_authorization_fields,
      dpop_proof: request.headers["DPoP"],
    )
    if result.success?
      render json: { request_uri: result.request_uri, expires_in: result.expires_in }, status: :created
    else
      render json: { error: result.error }, status: result.status
    end
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error(
      JitLogEvent.format(
        "oidc.par.storage_unavailable", surface: pushed_authorization_request_surface,
                                        error_class: e.class.name, request_id: request.request_id,
      ),
    )
    render json: { error: "temporarily_unavailable" }, status: :service_unavailable
  end

  private

  def enforce_pushed_authorization_request_body_size!
    return render_par_error("invalid_request", :bad_request) unless
      request.media_type == "application/x-www-form-urlencoded"

    raw_body = request.get_header(RequestBodySizeLimit::OAUTH_PAR_RAW_BODY_HEADER)
    return render_par_error("invalid_request", :bad_request) unless raw_body.is_a?(String)
    return render_par_error("invalid_request", :payload_too_large) if raw_body.bytesize > MAX_BODY_BYTES

    nil
  end

  def parse_pushed_authorization_request_form!
    return render_par_error(
      "invalid_request",
      :bad_request,
    ) unless request.media_type == "application/x-www-form-urlencoded"
    return render_par_error("invalid_request", :bad_request) if request.query_string.present?

    fields = URI.decode_www_form(request.get_header(RequestBodySizeLimit::OAUTH_PAR_RAW_BODY_HEADER))
    return render_par_error("invalid_request", :bad_request) if fields.length > MAX_FORM_FIELDS

    names = fields.map(&:first)
    return render_par_error("invalid_request", :bad_request) unless names.uniq.length == names.length

    oversized =
      fields.any? do |name, value|
        limit = (name == "client_assertion") ? MAX_ASSERTION_BYTES : MAX_OTHER_FIELD_BYTES
        value.bytesize > limit
      end
    return render_par_error("invalid_request", :bad_request) if oversized

    @pushed_authorization_fields = fields.to_h
    nil
  rescue ArgumentError
    render_par_error("invalid_request", :bad_request)
  end

  def render_par_error(error, status)
    render json: { error: }, status:
  end

  def pushed_authorization_request_surface
    raise NotImplementedError, "the Visa PAR controller must define its realm surface"
  end

  def pushed_authorization_request_resource_type
    raise NotImplementedError, "the Visa PAR controller must define its OIDC resource type"
  end
end
