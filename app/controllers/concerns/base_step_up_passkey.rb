# frozen_string_literal: true

module BaseStepUpPasskey
  extend ActiveSupport::Concern
  include ::AuthCeremonySidCookie
  include ::DefaultNoStore
  include ::BrowserNavigationRequest
  include ::RegisteredRpFormTargets

  MAX_ASSERTION_BYTES = 24_576

  public

  def show
    return refuse_step_up_passkey if request.head? || speculative_navigation_request?

    if @step_up_ceremony.allowed_methods_array.include?("passkey")
      response.set_header("Referrer-Policy", "same-origin")
    end
    render "auth/shared/step_up_passkey", layout: false, locals: { realm: step_up_realm }
  end

  def options
    options = Webauthn::AssertionVerifier.options_for(
      config: webauthn_config, allow_ids: [], purpose: :ordinary_step_up,
    )
    challenge_id = Webauthn::ChallengeStore.new(session).issue!(
      challenge: options.challenge, **challenge_binding, durable: true,
    )
    render json: { challenge_id:, options: Webauthn::OptionsSerializer.as_json(options) }
  end

  def create
    assertion_json = params.expect(:assertion_json)
    return refuse_step_up_passkey unless assertion_json.is_a?(String) &&
      assertion_json.bytesize.between?(1, MAX_ASSERTION_BYTES)

    assertion = JSON.parse(assertion_json)
    challenge = Webauthn::ChallengeStore.new(session).consume_fapi!(params.expect(:challenge_id), **challenge_binding)
    result = ClientAuthPasskeyAuthenticator.new(realm: step_up_realm).step_up(
      credential_params: assertion, challenge:, expected_subject: @step_up_ceremony.actor_ref,
    )
    return head :service_unavailable if result.unavailable?
    return refuse_step_up_passkey unless result.success?

    @step_up_ceremony.record_verification!(
      method: "passkey", aal: "aal1", phishing_resistant: true, user_verified: true,
      verified_at: @step_up_ceremony.class.database_now,
      verified_credential_ref: Digest::SHA256.hexdigest(assertion.fetch("rawId")),
    )
    redirect_to_step_up_completion
  end

  def cancel
    redirect_step_up_error
  end

  private

  def redirect_step_up_error(policy_refused: false)
    target = BaseStepUpCancellation.call(ceremony: @step_up_ceremony, policy_refused:)
    delete_auth_ceremony_sid_cookie!
    reset_session
    redirect_to(target, status: :see_other, allow_other_host: true)
  rescue BaseStepUpCancellation::Refused, ActiveRecord::RecordNotFound, IdentityStepUpCeremonyContract::Error
    head :conflict
  end

  def redirect_to_step_up_completion
    target = URI.join(OidcIssuer.for_resource_type(self.class::ADMISSION_RESOURCE_TYPE), "/verification/completion")
    target.query = URI.encode_www_form(transaction_id: @step_up_ceremony.transaction_id)
    delete_auth_ceremony_sid_cookie!
    reset_session
    redirect_to(target.to_s, status: :see_other, allow_other_host: true)
  end

  def load_step_up_passkey_ceremony
    response.set_header("Referrer-Policy", "no-referrer")
    model = BaseAuthAdmissionCoordinator.ceremony_session_class(step_up_realm.to_s)
    auth_session = model.find_active_by_raw_sid(read_auth_ceremony_sid_cookie)
    unless auth_session&.admitted? && auth_session.admission_purpose == "step_up_handoff"
      return refuse_step_up_passkey
    end

    ceremony_model = (step_up_realm == :app) ? ClientStepUpCeremonyTransaction : OperatorStepUpCeremonyTransaction
    @step_up_ceremony =
      ceremony_model.connection_owner.connected_to(role: :writing) do
        ceremony_model.find_by(transaction_id: auth_session.step_up_ceremony_transaction_ref)
      end
    unless @step_up_ceremony&.purpose == "step_up" && @step_up_ceremony.status == "pending"
      return refuse_step_up_passkey
    end
    return redirect_step_up_error if @step_up_ceremony.expired?(now: ceremony_model.database_now)

    allow_base_step_up_form_targets!(realm: self.class::ADMISSION_RESOURCE_TYPE, via_visa: true)
    return unless %w(show options create).include?(action_name)

    allowed_methods = @step_up_ceremony.allowed_methods_array
    return if allowed_methods.include?("passkey")
    return if action_name == "show" && step_up_realm == :app && (allowed_methods & %w(totp email_otp)).any?

    redirect_step_up_error(policy_refused: true)
  end

  def challenge_binding
    config = webauthn_config
    {
      purpose: :step_up,
      surface: step_up_realm,
      rp_id: config.rp_id,
      origin: config.origin,
      actor_global_key: @step_up_ceremony.transaction_id,
    }
  end

  def webauthn_config
    Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(step_up_realm))
  end

  def step_up_realm = self.class::ADMISSION_SURFACE.to_sym

  def refuse_step_up_passkey
    render plain: "パスキーを確認できませんでした。", status: :bad_request
  end
end
