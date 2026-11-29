# frozen_string_literal: true

# Creates the Visa and Auth records in the PAR consumer's cell transaction.
class BaseStepUpAuthorization
  MODELS = {
    "app" => [ClientStepUpCeremonyTransaction, ClientOidcStepUpBinding].freeze,
    "org" => [OperatorStepUpCeremonyTransaction, OperatorOidcStepUpBinding].freeze,
  }.freeze

  class << self
    public

    def call(surface:, params:, binding:, browser_nonce:, now:)
      ceremony_model, binding_model = MODELS.fetch(surface)
      root = binding.root
      subject = root.subject_public_id
      methods = allowed_methods(surface, root)
      return if methods.empty?

      transaction = OidcAuthorizationTransactionCoordinator.issue!(
        surface:, intent: "step_up", params:, now:,
      ).transaction
      ceremony = ceremony_model.create_transaction!(
        surface:, actor_ref: subject, session_ref: root.public_id, required_scope: "oidc_authorization",
        allowed_methods: methods, user_verification_required: false, now:, expires_at: transaction.expires_at,
      )
      binding_model.create!(
        authorization_transaction: transaction, step_up_ceremony_transaction: ceremony,
        grant: binding.grant,
      )
      handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
        transaction: ceremony, base_browser_nonce: browser_nonce, base_token: root,
      )
      BaseStepUpAudit.record!(
        authorization: transaction, ceremony:, grant: binding.grant,
        event_type: "step_up.requested", reason_code: "requested",
        payload: { rp_state_ref: BaseStepUpAudit.state_reference(transaction), return_target_kind: "relative" },
      )
      [transaction, handoff]
    end

    private

    def allowed_methods(surface, root)
      proof = ClientAuthApiClient.new(realm: surface.to_sym).call(
        operation: "step_up_account_status", attributes: { sub: root.subject_public_id },
      )
      return [] unless proof.verified? && proof.claims["result"] == "verified" &&
        proof.claims["sub"] == root.subject_public_id
      return [] if surface == "app" && proof.claims["authentication_epoch"] != root.authentication_epoch

      permitted = BaseStepUpMethodPolicy.for(realm: surface, security_mode_id: proof.claims["security_mode_id"]).keys
      return permitted unless surface == "app"

      available = proof.claims.fetch("available_methods")
      permitted.select { |method| available.include?(method.to_s) }
    end
  end
end
