# frozen_string_literal: true

module SettingsSocialLinkOauthPhases
  ADMISSION_KEY = "umaxica.settings_social_link.admission"
  CONTEXT_KEY = "umaxica.settings_social_link.oauth_context"
  BROWSER_BINDING_KEY = :browser_flow_binding_secret
  INTENT = "settings_link"
  PROVIDER_FAILURES = %i(invalid_credentials timeout failed_to_connect).freeze

  public

  def session
    @settings_oauth_session ||= env.fetch(CONTEXT_KEY) { {} }
  end

  def request_phase
    admission = env.fetch(ADMISSION_KEY)
    status, headers, body = super
    return [status, headers, body] unless status == 302

    state = session.fetch("omniauth.state")
    expires_at = [admission.expires_at, Time.current + OauthCallbackStateable::TTL_SECONDS.seconds].min
    browser_binding = env.fetch("rack.session").fetch(BROWSER_BINDING_KEY)
    value = SettingsSocialLinkCallbackCookieValue.seal(
      state:, browser_binding:, expires_at:, context: {
        "oauth" => session,
        "attempt_ref" => admission.attempt_ref,
        "flow_id" => admission.flow_id,
        "client_ref" => admission.client_ref,
        "provider" => admission.provider,
        "expires_at" => admission.expires_at.iso8601,
      },
    )
    unless SocialAuthCallbackStateStore.issue!(state:, provider: admission.provider, intent: INTENT)
      raise ArgumentError, "Settings OAuth callback admission unavailable"
    end

    Rack::Utils.set_cookie_header!(
      headers, SettingsSocialLinkCallbackCookieValue.name(state),
      value:, expires: expires_at, path: "/", secure: true, httponly: true, same_site: :lax,
    )
    headers["cache-control"] = "private, no-store"
    headers["referrer-policy"] = "no-referrer"
    [303, headers, body]
  end

  def callback_phase
    admission = env.fetch(ADMISSION_KEY)
    state = request.params["state"]
    unless admission.provider == options.name && !csrf_detected? &&
        SocialAuthCallbackStateStore.consume!(state:, provider: admission.provider, intent: INTENT)
      return fail!(:callback_refused)
    end

    @settings_callback_claimed = true
    error = request.params["error"] || request.params["error_reason"]
    return super unless error

    complete_provider_failure((error == "access_denied") ? "cancelled" : "refused")
  end

  def fail!(reason, _exception = nil)
    if @settings_callback_claimed && PROVIDER_FAILURES.include?(reason)
      return complete_provider_failure("refused")
    end

    refusal
  end

  private

  def complete_provider_failure(outcome)
    destination = SettingsSocialLinkCandidateOperation.call(admission: env.fetch(ADMISSION_KEY), outcome:)
    [303, { "location" => destination, "cache-control" => "private, no-store", "referrer-policy" => "no-referrer" }, []]
  rescue SettingsSocialLinkCandidateOperation::Refused
    refusal
  rescue SettingsSocialLinkCandidateOperation::Unavailable
    [503, { "cache-control" => "private, no-store", "referrer-policy" => "no-referrer" }, []]
  end

  def refusal
    [
      400,
      { "cache-control" => "private, no-store",
        "referrer-policy" => "no-referrer",
        "content-type" => "text/plain; charset=utf-8", },
      [I18n.t("sign.app.authentication.operation_unavailable")],
    ]
  end

  public

  def omniauth_params
    {}
  end

  def callback_url
    "#{Rails.configuration.x.boot_config.fetch(:hosts).auth_service}#{options.callback_path}"
  end
end
