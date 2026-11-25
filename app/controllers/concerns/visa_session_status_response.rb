# typed: false
# frozen_string_literal: true

module VisaSessionStatusResponse
  REALMS = {
    "app" => ["client", "base-app-ww", OpAppGrant, ClientOidcLogoutOperation].freeze,
    "org" => ["operator", "base-org-ww", OpOrgGrant, OperatorOidcLogoutOperation].freeze,
  }.freeze

  public

  def create
    realm = self.class::VISA_REALM
    resource_type, client_id, grant_class, operation_class = REALMS.fetch(realm)
    return head :unauthorized unless authenticated_client?(resource_type, client_id)

    sid = params[:sid]
    return head :bad_request unless sid.is_a?(String) && sid.bytesize == PublicId::GENERATION_SIZE

    state = params[:state]
    return head :bad_request unless state.nil? || (state.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(state))

    writer = grant_class.connection_class_for_self
    status =
      writer.connected_to(role: :writing) do
        next unless writer.database_writer_available?

        outcome = operation_outcome(operation_class, realm:, client_id:, sid:, state:) if state
        grant = grant_class.find_by(public_id: sid, oidc_client_id: client_id)
        now = grant_class.database_now
        deadline = grant&.active_until(now)
        result = { active: deadline.present? }
        result[:expires_in] = [(deadline - now).floor, 300].min if deadline
        result[:outcome] = outcome if state
        result
      end
    return head :service_unavailable unless status

    render json: status
  rescue ActiveRecord::ActiveRecordError, PG::Error
    head :service_unavailable
  end

  private

  def operation_outcome(operation_class, realm:, client_id:, sid:, state:)
    evidence_ref = OidcLogoutOperation.evidence_ref(realm:, client_id:, sid:, state:)
    outcome = operation_class.where(operation_digest: evidence_ref.delete_prefix("oidc_logout:"))
      .where("expires_at > CURRENT_TIMESTAMP").pick(:outcome)
    %w(cancelled stopped).include?(outcome) ? outcome : "unknown"
  end

  def authenticated_client?(resource_type, client_id)
    return false unless params[:client_id] == client_id
    return false unless params[:client_assertion_type] == OidcClientAssertionJwt::ASSERTION_TYPE

    assertion = params[:client_assertion]
    return false unless assertion.is_a?(String) && assertion.bytesize <= 8192

    endpoint = "#{OidcIssuer.for_resource_type(resource_type)}/oidc/session_status"
    result = OidcClientRegistry.verify_client_assertion(client_id, assertion, token_url: endpoint)
    result.authenticated? && result.step_up_claims_state == :none
  end
end
