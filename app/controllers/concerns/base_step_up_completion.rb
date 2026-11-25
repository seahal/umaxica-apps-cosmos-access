# frozen_string_literal: true

module BaseStepUpCompletion
  extend ActiveSupport::Concern
  include ::BrowserNavigationRequest
  include ::BaseAdmissionBrowserBinding
  include ::RegisteredRpFormTargets

  public

  def show
    return head :bad_request unless document_navigation_request? && !speculative_navigation_request? && !request.head?

    @transaction_ref = verified_ceremony!.transaction_id
    realm = BasePushedAuthorizationConsumer::REALMS.fetch(self.class.base_admission_surface_name)
    allow_base_step_up_form_targets!(realm: realm.resource_type)
    render "visa/shared/step_up_completion", layout: false
  rescue BaseStepUpCodeIssuer::Refused, ActiveRecord::RecordNotFound
    head :bad_request
  end

  def create
    ceremony = verified_ceremony!
    target = completion_location(ceremony)
    session.delete(BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY)
    redirect_to(target, status: :see_other, allow_other_host: true)
  rescue BaseStepUpCodeIssuer::Refused, ActiveRecord::RecordNotFound,
         BaseStepUpCancellation::Refused, OidcAuthorizationCodeIssuance::LifetimeExhausted,
         IdentityStepUpCeremonyContract::Error
    head :conflict
  end

  private

  def completion_location(ceremony)
    return BaseStepUpCancellation.call(ceremony:) if ceremony.expired?(now: ceremony.class.database_now)

    BaseStepUpCodeIssuer.call(ceremony:)
  rescue BaseStepUpCodeIssuer::PolicyRefused
    BaseStepUpCancellation.call(ceremony:, policy_refused: true)
  end

  def verified_ceremony!
    response.set_header("Cache-Control", "private, no-store")
    response.set_header("Referrer-Policy", "no-referrer")
    reference = params[:transaction_id]
    root = current_session
    nonce = base_admission_browser_nonce
    unless reference.is_a?(String) && reference.bytesize == 21 && root &&
        BasePushedAuthorizationConsumer::TOKEN.match?(nonce)
      raise BaseStepUpCodeIssuer::Refused
    end

    models = BasePushedAuthorizationConsumer::REALMS.fetch(self.class.base_admission_surface_name)
    models.connection.connected_to(role: :writing) do
      ceremony = self.class::CEREMONY_MODEL.find_by!(transaction_id: reference, purpose: "step_up")
      link = self.class::STEP_UP_BINDING_MODEL.find_by!(step_up_ceremony_transaction_id: ceremony.id)
      context = models.context.find_by!(transaction_id: link.authorization_transaction_id)
      check_ceremony!(ceremony, root, context, nonce)
      ceremony
    end
  end

  def check_ceremony!(ceremony, root, context, nonce)
    browser_digest = Digest::SHA256.digest(Base64.urlsafe_decode64(nonce))
    return if ceremony.verified? &&
      ceremony.actor_ref == root.subject_public_id && ceremony.session_ref == root.public_id &&
      ActiveSupport::SecurityUtils.secure_compare(context.browser_digest, browser_digest)

    raise BaseStepUpCodeIssuer::Refused
  end
end
