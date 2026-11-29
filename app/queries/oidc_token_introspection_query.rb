# frozen_string_literal: true

class OidcTokenIntrospectionQuery
  class Unavailable < StandardError; end

  INACTIVE = { active: false }.freeze
  ACCESS_CLAIMS = %w(client_id sub iat scope iss aud sid cnf).freeze
  MAX_TOKEN_BYTES = 8192
  GRANTS = { "client" => OpAppGrant, "operator" => OpOrgGrant }.freeze

  def initialize(client:, resource_type:)
    @client = client
    @resource_type = resource_type
    @grant_class = GRANTS.fetch(resource_type)
  end

  public

  def call(token:)
    return INACTIVE unless token.bytesize.between?(1, MAX_TOKEN_BYTES)

    writer = grant_class.connection_class_for_self
    writer.connected_to(role: :writing) do
      raise Unavailable, "Visa session writer is unavailable" unless writer.database_writer_available?

      grant_class.uncached do
        # The two issued formats are disjoint, so a request hint cannot alter the lookup.
        case token.count(".")
        when 1 then refresh_metadata(token)
        when 2 then access_metadata(token)
        else INACTIVE
        end
      end
    end
  rescue ActiveRecord::RecordNotFound, RpSession::IssuanceRejected
    INACTIVE
  end

  private

  attr_reader :client, :resource_type, :grant_class

  def access_metadata(token)
    payload = AuthenticationTokenService.decode(
      token, host: OidcIssuer.host_for_resource_type(resource_type), resource_type:,
             issuer: OidcIssuer.for_resource_type(resource_type), audiences: [client.aud],
             jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
    )
    return INACTIVE unless payload && payload["client_id"] == client.client_id

    with_active_grant(payload["sid"]) do |grant, now, deadline|
      expiration = [payload.fetch("exp"), deadline.to_i].min
      next INACTIVE unless expiration > now.to_i && grant.matches_access_token_claims?(payload)

      token_type = payload.dig("cnf", "jkt") ? "DPoP" : "Bearer"
      payload.slice(*ACCESS_CLAIMS).merge(active: true, exp: expiration, token_type:)
    end
  end

  def refresh_metadata(token)
    public_id, verifier = ::ClientToken.parse_refresh_token(token)
    return INACTIVE unless verifier

    with_active_grant(public_id) do |grant, now, deadline|
      next INACTIVE unless deadline.to_i > now.to_i && grant.refresh_credential_matches?(verifier, now:)

      {
        active: true,
        client_id: client.client_id,
        sub: grant.subject_public_id,
        exp: deadline.to_i,
        scope: grant.oidc_scope,
        iss: OidcIssuer.for_resource_type(resource_type),
        sid: grant.public_id,
      }.compact
    end
  end

  def with_active_grant(sid)
    return INACTIVE unless sid.is_a?(String) && sid.bytesize == PublicId::GENERATION_SIZE

    grant = grant_class.find_by(public_id: sid, oidc_client_id: client.client_id)
    return INACTIVE unless grant

    # Use the same device -> root -> grant order as issuance and stops. Recheck on the writer
    # after acquiring those locks so an earlier grant snapshot cannot authorize introspection.
    grant.with_parent_and_self_lock do
      next INACTIVE unless grant.oidc_client_id == client.client_id && grant.public_id == sid

      now = grant_class.database_now
      deadline = grant.active_until(now)
      deadline ? yield(grant, now, deadline) : INACTIVE
    end
  end
end
