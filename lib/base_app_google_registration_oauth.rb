# typed: false
# frozen_string_literal: true

require "omniauth/strategies/google_oauth2"
require_relative "external_authentication_infrastructure_omniauth_google_oidc_enforcement"

class BaseAppGoogleRegistrationOauth
  START_PATH = "/social/google/registration"
  LOGIN_PATH = "/social/google/session"
  CALLBACK_PATH = "/social/google/callback"

  module RegistrationPhases
    public

    def request_phase
      intent = request.path.end_with?("/session") ? "login" : "signup"
      return unavailable unless start_available?(intent)

      if intent == "login" && !AppSignInPageBindingValue.matches?(session, request.params["ceremony"])
        return ended_sign_in
      end

      admitted = resolve_admission(intent)
      return ended_sign_in if intent == "login" && admitted.authentication_evidence_recorded?

      unless claim_provider_start!(admitted)
        return (intent == "login") ? ended_sign_in : fail!(:admission_refused)
      end

      clear_stale_oauth_session!
      session[registration_context_key] =
        BaseAppGoogleRegistrationAdmission.context_for(admitted, intent:)
      super
    rescue BaseAuthAdmissionCoordinator::Denied => e
      return expired_sign_in if e.code == "expired_admission"

      (intent == "login") ? ended_sign_in : fail!(:admission_refused)
    rescue ActiveRecord::ActiveRecordError
      (intent == "login") ? ended_sign_in : fail!(:admission_refused)
    end

    def claim_provider_start!(admitted)
      BaseAppGoogleRegistrationAdmission.with_live_admission!(
        admitted:, entry_ref: session[BaseFapiAuthAdmission::SESSION_KEY],
      ) do |_binding, ceremony|
        ceremony.status_id == AuthCeremonySession::STATUS_ADMITTED
      end
    end

    def callback_phase
      context = session[registration_context_key]
      state = request.params["state"]
      expected_state = session[callback_state_key]
      return ended_sign_in unless context.is_a?(Hash) && state.is_a?(String) && state.present? &&
        expected_state.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(state, expected_state)

      intent = context["intent"]
      return ended_sign_in unless %w(login signup).include?(intent)

      admitted = resolve_admission(intent)
      return ended_sign_in unless context == BaseAppGoogleRegistrationAdmission.context_for(admitted, intent:)
      return ended_sign_in if intent == "login" && admitted.authentication_evidence_recorded?
      return ended_sign_in unless BaseAppGoogleRegistrationAdmission.consume_callback_state!(
        admitted:, entry_ref: session[BaseFapiAuthAdmission::SESSION_KEY], state:, provider: options.name, intent:,
      )

      @app_callback_claimed = true
      session.delete(callback_state_key)
      return fail!(:callback_refused) if csrf_detected?

      super
    rescue BaseAuthAdmissionCoordinator::Denied => e
      return expired_sign_in if e.code == "expired_admission"

      @app_callback_claimed ? fail!(:admission_refused) : ended_sign_in
    rescue ActiveRecord::ActiveRecordError, KeyError
      @app_callback_claimed ? fail!(:admission_refused) : ended_sign_in
    end

    def authorize_params
      parameters = super
      state = parameters.fetch(:state)
      intent = session.fetch(registration_context_key).fetch("intent")
      admitted = resolve_admission(intent)
      BaseAppGoogleRegistrationAdmission.with_live_admission!(
        admitted:, entry_ref: session[BaseFapiAuthAdmission::SESSION_KEY],
      ) do |_binding, _ceremony|
        raise ArgumentError, "OAuth state is unavailable" unless SocialAuthCallbackStateStore.issue!(
          state:, provider: options.name, intent:,
        )

        session[callback_state_key] = state
      end
      parameters
    end

    def callback_url
      "#{Rails.configuration.x.boot_config.fetch(:hosts).auth_service}#{options.callback_path}"
    end

    def fail!(reason, _exception = nil)
      code =
        %i(admission_refused callback_refused authenticity_error
           csrf_detected).include?(reason) ? reason : :provider_failure
      Rails.logger.info(JitLogEvent.format("auth.social_oauth.refused", provider: options.name, code:))
      request.session_options[:skip] = true if @app_callback_claimed
      [
        400,
        { "content-type" => "text/plain; charset=utf-8",
          "cache-control" => "no-store",
          "referrer-policy" => "no-referrer", },
        ["#{options.name.capitalize} 登録を確認できません。最初からやり直してください"],
      ]
    end

    private

    def start_available?(intent)
      flags = ExternalAuthentication::FlipperProviderAvailabilityAdapter::PROVIDER_FEATURE_NAMES
      provider_flag = flags.fetch(options.name)
      flow = (intent == "signup") ? "sign_up" : "sign_in"
      SignEntryAvailabilityResolver.call(surface: "app", flow:).available? && FeatureFlags.enabled?(provider_flag)
    rescue ActiveRecord::ActiveRecordError
      false
    end

    def unavailable
      Rails.logger.info(JitLogEvent.format("auth.social_oauth.unavailable", provider: options.name))
      [
        503,
        { "content-type" => "text/plain; charset=utf-8",
          "cache-control" => "no-store",
          "referrer-policy" => "no-referrer", },
        ["ソーシャル認証を利用できません。しばらくしてからお試しください"],
      ]
    end

    def ended_sign_in
      request.session_options[:skip] = true
      [
        410,
        {
          "content-type" => "text/plain; charset=utf-8",
          "cache-control" => "private, no-store",
          "referrer-policy" => "no-referrer",
          "content-security-policy" => "default-src 'none'; frame-ancestors 'none'; base-uri 'none'",
        },
        [I18n.t("sign.app.authentication.operation_unavailable")],
      ]
    end

    def expired_sign_in
      request.session_options[:skip] = true
      [
        410,
        {
          "content-type" => "text/plain; charset=utf-8",
          "cache-control" => "private, no-store",
          "referrer-policy" => "no-referrer",
          "content-security-policy" => "default-src 'none'; script-src 'none'; frame-ancestors 'none'; base-uri 'none'",
        },
        [I18n.t("sign.app.authentication.sign_in_expired")],
      ]
    end

    STALE_OAUTH_SESSION_KEYS = %w(
      base_app_google_registration_oauth
      base_app_google_registration_oauth_state
      base_app_apple_registration_oauth
      base_app_apple_registration_oauth_state
      omniauth.state
      omniauth.nonce
      omniauth.pkce.verifier
      omniauth.origin
      omniauth.params
    ).freeze

    def clear_stale_oauth_session!
      STALE_OAUTH_SESSION_KEYS.each { |key| session.delete(key) }
    end

    def callback_state_key = "#{registration_context_key}_state"

    def registration_context_key = "base_app_#{options.name}_registration_oauth"

    def resolve_admission(intent)
      cookie = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
      BaseAppGoogleRegistrationAdmission.resolve!(
        entry_ref: session[BaseFapiAuthAdmission::SESSION_KEY], raw_sid: request.cookies[cookie], intent:,
        registration_sign_in_ref: session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY],
      )
    end
  end

  class Strategy < OmniAuth::Strategies::GoogleOauth2
    prepend ExternalAuthenticationInfrastructureOmniauthGoogleOidcEnforcement
    prepend RegistrationPhases
  end

  def initialize(app, *credentials)
    @app = app
    @strategy = build_strategy(app, *credentials, request_path: self.class::START_PATH)
    @login_strategy = build_strategy(app, *credentials, request_path: self.class::LOGIN_PATH)
  end

  private

  def build_strategy(app, client_id, client_secret, request_path:)
    Strategy.new(
      app, client_id, client_secret, name: "google",
                                     request_path:, callback_path: CALLBACK_PATH, scope: "openid",
                                     access_type: "online", prompt: "select_account", pkce: true, skip_info: true,
    )
  end

  public

  def call(env)
    request = ActionDispatch::Request.new(env)
    return @app.call(env) unless allowed?(request)

    strategy = (request.path == self.class::LOGIN_PATH) ? @login_strategy : @strategy
    status, headers, body = strategy.call(env)
    status = 303 if request.post? && status == 302
    [status, headers, body]
  end

  private

  def allowed?(request)
    host = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
    return false unless request.host == host && request.ssl?
    return false unless RuntimeRole.serves?("auth/app/base_app_google_callbacks")

    return true if request.post? && [self.class::START_PATH, self.class::LOGIN_PATH].include?(request.path)

    request.path == self.class::CALLBACK_PATH && request.get? &&
      !request.headers["Sec-Purpose"].to_s.match?(/prefetch|prerender/i)
  end
end
