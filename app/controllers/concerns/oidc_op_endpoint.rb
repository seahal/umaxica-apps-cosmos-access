# typed: false
# frozen_string_literal: true

module OidcOpEndpoint
  extend ActiveSupport::Concern

  private

  def skip_oauth_session!
    request.session_options[:skip] = true
  end

  def set_oauth_cache_headers
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
  end

  def render_oauth_userinfo(resource_type:)
    authorization = oauth_userinfo_authorization
    return render_oauth_dpop_error(authorization.fetch(:error)) if authorization[:error]

    result = ::OidcAccessTokenAuthenticator.call(
      access_token: authorization.fetch(:access_token),
      resource_type: resource_type,
      host: request.host,
      authorization_scheme: "DPoP",
      dpop_proof: request.headers["DPoP"],
      request_method: request.request_method,
      request_uri: request.original_url,
    )
    return render_oauth_dpop_error(result.error) unless result.success?

    return render_oauth_dpop_error("invalid_token") unless active_userinfo_grant?(resource_type, result)

    render json: { sub: result.principal_public_id }
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error(
      JitLogEvent.format("oidc.userinfo.dependency_unavailable", error_class: e.class.name),
    )
    render json: { error: "temporarily_unavailable" }, status: :service_unavailable
  end

  def active_userinfo_grant?(resource_type, result)
    grant_class = { "client" => OpAppGrant, "operator" => OpOrgGrant }.fetch(resource_type)
    writer = grant_class.connection_class_for_self
    payload = result.payload
    writer.connected_to(role: :writing) do
      raise ActiveRecord::ConnectionNotEstablished unless writer.database_writer_available?

      grant_class.uncached do
        grant = grant_class.find_by(public_id: payload["sid"], oidc_client_id: payload["client_id"])
        return false unless grant

        grant.with_parent_and_self_lock do
          now = grant_class.database_now
          grant.active?(now) && payload["exp"] > now.to_i &&
            grant.matches_access_token_claims?(payload) && grant.subject_public_id == result.principal_public_id
        end
      end
    end
  rescue ActiveRecord::RecordNotFound, RpSession::IssuanceRejected
    false
  end

  def oauth_userinfo_authorization
    return { error: "invalid_request" } if oauth_userinfo_alternate_transport?

    header = ::AuthAuthorizationHeader.value(request).to_s
    return { error: "missing_token" } if header.blank?

    match = /\ADPoP[ \t]+([^\s]+)\z/i.match(header)
    return { error: "invalid_token" } unless match

    { access_token: match[1] }
  end

  def render_oauth_dpop_error(error)
    case error
    when "missing_token"
      response.set_header("WWW-Authenticate", "DPoP")
      render json: {}, status: :unauthorized
    when "invalid_request"
      response.set_header("WWW-Authenticate", 'DPoP error="invalid_request"')
      render json: { error: error }, status: :bad_request
    when "insufficient_scope"
      response.set_header("WWW-Authenticate", 'DPoP error="insufficient_scope", scope="openid"')
      render json: { error: error }, status: :forbidden
    when "invalid_token"
      response.set_header("WWW-Authenticate", 'DPoP error="invalid_token"')
      render json: { error: error }, status: :unauthorized
    else
      response.set_header("WWW-Authenticate", "DPoP")
      render json: { error: error }, status: :unauthorized
    end
  end

  def oauth_userinfo_alternate_transport?
    params.key?(:access_token) || params.key?("access_token")
  end
end
