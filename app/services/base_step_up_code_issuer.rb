# frozen_string_literal: true

# Exchanges a verified Auth ceremony for a Visa authorization code on the existing OP session.
class BaseStepUpCodeIssuer
  class Refused < StandardError; end

  class PolicyRefused < Refused; end

  REALMS = {
    "app" => [ClientOidcStepUpBinding, ClientToken, ClientOidcAuthorizationCode, "client", :client_token_id].freeze,
    "org" => [
      OperatorOidcStepUpBinding, OperatorToken, OperatorOidcAuthorizationCode, "operator", :operator_token_id,
    ].freeze,
  }.freeze

  class << self
    public

    def call(ceremony:)
      model, token_model, code_model, resource_type, token_key = REALMS.fetch(ceremony.surface)
      model.connection_class_for_self.connected_to(role: :writing) do
        link = model.includes(:authorization_transaction, :grant, :step_up_ceremony_transaction)
          .find_by!(step_up_ceremony_transaction_id: ceremony.id)
        raise Refused unless link.step_up_ceremony_transaction == ceremony

        grant = link.grant
        proof = account_proof!(ceremony)
        model.transaction do
          transaction = link.authorization_transaction
          validate_callback!(transaction, resource_type)
          root = token_model.find_by(id: grant[token_key])
          live = BaseStepUpSessionBinding.call(resource_type:, client_id: transaction.client_id, current_root: root)
          raise Refused unless live && live.grant.id == grant.id

          ceremony.lock!
          now = model.database_now
          method = verified_method!(ceremony, live.root, proof, now)
          code = issue_code!(transaction, ceremony, live, code_model, method)

          OidcAuthorizeCoordinator.rp_redirect_url(
            redirect_uri: transaction.redirect_uri, resource_type:,
            response_params: [["code", code], ["state", transaction.state]],
          )
        end
      end
    end

    private

    def account_proof!(ceremony)
      result = ClientAuthApiClient.new(realm: ceremony.surface.to_sym).call(
        operation: "step_up_account_status", attributes: { sub: ceremony.actor_ref },
      )
      return result.claims if result.verified? && result.claims["result"] == "verified"

      raise Refused
    end

    def verified_method!(ceremony, root, proof, now)
      raise Refused unless ceremony.purpose == "step_up" && ceremony.verified? && !ceremony.expired?(now:) &&
        ceremony.actor_ref == root.subject_public_id && ceremony.session_ref == root.public_id &&
        ceremony.token_binding == root.public_id && proof["sub"] == ceremony.actor_ref && proof["exp"] > now.to_i &&
        (ceremony.surface == "org" || proof["authentication_epoch"] == root.authentication_epoch)

      method = ceremony.method.to_sym
      policy = BaseStepUpMethodPolicy.for(realm: ceremony.surface, security_mode_id: proof["security_mode_id"])
      policy.fetch(method) { raise PolicyRefused }
    end

    def validate_callback!(transaction, resource_type)
      path = AuthBoundaryAuthorityMap::BASE_STEP_UP_CALLBACK_PATHS[transaction.client_id]
      unless path && OidcClientRegistry.valid_redirect_uri?(
        transaction.client_id, transaction.redirect_uri, resource_type:,
      ) && URI.parse(transaction.redirect_uri).path == path
        raise Refused
      end
    end

    def issue_code!(transaction, ceremony, live, code_model, method)
      raise Refused unless transaction.intent == "step_up" && transaction.surface == ceremony.surface

      root = live.root
      transaction.register_authentication!(
        actor_ref: ceremony.actor_ref, session_ref: root.public_id, auth_method: method,
        acr: OidcAuthorizeRequestResolver::STEP_UP_ACR, authentication_event_at: ceremony.verified_at,
      )
      transaction.finalize_base! do |locked, now|
        code, = code_model.issue!(transaction: locked, root:, now:)
        ceremony.commit_consumption!(now:)
        BaseStepUpAudit.record!(
          authorization: locked, ceremony:, grant: live.grant,
          event_type: "step_up.committed", reason_code: "completed",
          payload: {
            op_context_ref: ceremony.transaction_id,
            grant_ref: live.grant.public_id,
            verified_method: ceremony.method,
            auth_time: ceremony.verified_at.to_i,
          },
        )
        { status: :success, browser_session_ref: root.public_id, code: }
      end.fetch(:code)
    end
  end
end
