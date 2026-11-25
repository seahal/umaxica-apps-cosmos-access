# typed: false
# frozen_string_literal: true

module BaseFapiVisaConfirmation
  extend ActiveSupport::Concern
  include ::BrowserNavigationRequest

  public

  def show
    apply_confirmation_headers
    return render_invalid unless document_navigation_request?
    return render_invalid if speculative_navigation_request?
    return render_invalid unless valid_reference_parameter?

    binding = BaseAuthAdmissionCoordinator.find_admission_binding_by_confirmation!(
      surface: confirmation_surface, reference: binding_ref,
    )
    confirm_binding!(binding)
    redirect_to(
      auth_confirmation_return_url(binding),
      status: :see_other,
      allow_other_host: true,
    )
  rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound,
         AuthAdmissionBinding::InvalidTransition, ArgumentError
    render_invalid
  rescue GovernanceLookupUnavailableError, ActiveRecord::ConnectionNotEstablished
    render plain: "認証サービスを利用できません。ログインを最初からやり直してください",
           status: :service_unavailable
  end

  private

  def apply_confirmation_headers
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    policy = request.content_security_policy.clone
    policy.script_src(:none)
    policy.frame_ancestors(:none)
    policy.base_uri(:none)
    policy.form_action(:self)
    request.content_security_policy = policy
  end

  def valid_reference_parameter?
    pairs = URI.decode_www_form(request.query_string)
    pairs.none? { |name, _| name == "binding_ref" } &&
      binding_ref.is_a?(String) && binding_ref.match?(AuthAdmissionBinding::REFERENCE_PATTERN)
  rescue ArgumentError
    false
  end

  def binding_ref = request.path_parameters.fetch(:binding_ref)

  def auth_confirmation_return_url(binding)
    url = auth_ceremony_binding_url(binding.entry_ref)
    return url unless binding.purpose == "step_up_handoff"

    uri = URI.parse(url)
    uri.path = "/verification/handoff"
    uri.to_s
  end

  def confirm_binding!(binding)
    step_up = binding.purpose == "step_up_handoff" && binding.parent_kind == :step_up_ceremony_transaction
    unless step_up || (binding.purpose == "authentication_handoff" && binding.parent_kind == :authorization_transaction)
      raise BaseAuthAdmissionCoordinator::Denied.new("binding purpose is invalid", code: "invalid_admission")
    end

    BaseAuthAdmissionCoordinator.with_admission_binding_lock!(binding) do |locked, transaction|
      validate_attached_parent!(locked, transaction, step_up:)

      nonce = session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY].to_s
      digest = AuthAdmissionBinding.browser_digest(surface: confirmation_surface, entry_ref: locked.entry_ref, nonce:)
      unless nonce.match?(/\A[A-Za-z0-9_-]{43}\z/) &&
          ActiveSupport::SecurityUtils.secure_compare(locked.base_browser_digest, digest)
        raise BaseAuthAdmissionCoordinator::Denied.new("browser binding mismatch", code: "session_binding_mismatch")
      end

      token = current_session
      unless locked.base_token_id == token&.id && (token.nil? || token.active_status?(token.class.database_now))
        raise BaseAuthAdmissionCoordinator::Denied.new("Visa session mismatch", code: "session_binding_mismatch")
      end

      locked.confirm_base!(base_token: token, browser_digest: digest)
    end
  end

  def validate_attached_parent!(locked, transaction, step_up:)
    decision_time = locked.class.database_now
    model = BaseAuthAdmissionCoordinator.ceremony_session_class(confirmation_surface)
    auth_session = model.find_by(id: locked.auth_ceremony_session_id)
    unless locked.attached? && locked.live?(now: decision_time) && auth_session&.active?(now: decision_time) &&
        locked.curfew_at > decision_time && valid_confirmation_parent?(transaction, decision_time, step_up:)
      raise BaseAuthAdmissionCoordinator::Denied.new("binding is unavailable", code: "invalid_admission")
    end
  end

  def valid_confirmation_parent?(transaction, now, step_up:)
    return false unless transaction && !transaction.expired?(now:)
    return transaction.status == "pending" if step_up

    transaction.pending? && !transaction.login_challenge_expired?(now:) &&
      BaseAuthAdmissionCoordinator.base_fapi_authorization_parent?(transaction, surface: confirmation_surface)
  end

  def confirmation_surface = self.class.base_admission_surface_name

  def render_invalid
    render plain: "認証要求を確認できません。ログインを最初からやり直してください",
           status: :bad_request
  end
end
