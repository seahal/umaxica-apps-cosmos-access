# frozen_string_literal: true

class BaseStepUpCancellation
  class Refused < StandardError; end

  MODELS = {
    "app" => [ClientOidcStepUpBinding, "client"].freeze,
    "org" => [OperatorOidcStepUpBinding, "operator"].freeze,
  }.freeze

  def self.call(ceremony:, policy_refused: false)
    model, resource_type = MODELS.fetch(ceremony.surface)
    model.connection_class_for_self.connected_to(role: :writing) do
      ceremony.with_lock do
        now = model.database_now
        unless ceremony.purpose == "step_up" && (ceremony.status == "pending" || ceremony.verified?)
          raise Refused
        end

        link = model.includes(:authorization_transaction, :grant).find_by!(step_up_ceremony_transaction_id: ceremony.id)
        authorization = link.authorization_transaction
        raise Refused unless valid_authorization?(authorization, resource_type)

        expired = ceremony.expired?(now:) || authorization.expired?(now:)
        if expired
          ceremony.commit_expiry!
        else
          ceremony.commit_cancellation!(now:)
        end
        audit!(authorization, ceremony, link.grant, expired:, policy_refused:)
        error = (policy_refused && !expired) ? "unmet_authentication_requirements" : "access_denied"
        OidcAuthorizeCoordinator.rp_redirect_url(
          redirect_uri: authorization.redirect_uri, resource_type:,
          response_params: [["error", error], ["state", authorization.state]],
        )
      end
    end
  end

  def self.audit!(authorization, ceremony, grant, expired:, policy_refused:)
    payload = { op_context_ref: ceremony.transaction_id }
    if expired
      event_type = "step_up.expired"
      reason_code = "expired"
    elsif policy_refused
      event_type = "step_up.failed"
      reason_code = "policy_refused"
      payload[:failure_code] = reason_code
    else
      event_type = "step_up.cancelled"
      reason_code = "user_cancelled"
    end
    BaseStepUpAudit.record!(authorization:, ceremony:, grant:, event_type:, reason_code:, payload:)
  end

  def self.valid_authorization?(authorization, resource_type)
    path = AuthBoundaryAuthorityMap::BASE_STEP_UP_CALLBACK_PATHS[authorization.client_id]
    authorization.intent == "step_up" && authorization.pending? &&
      path.present? && OidcClientRegistry.valid_redirect_uri?(
        authorization.client_id, authorization.redirect_uri, resource_type:,
      ) && URI.parse(authorization.redirect_uri).path == path
  end

  public_class_method :call
  private_class_method :audit!, :valid_authorization?
end
