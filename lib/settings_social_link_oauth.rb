# frozen_string_literal: true

require_relative "settings_social_link_oauth_phases"

class SettingsSocialLinkOauth
  START_PATH = "/social/link_handoff"
  CALLBACKS = {
    BaseAppGoogleRegistrationOauth::CALLBACK_PATH => "google",
    BaseAppAppleRegistrationOauth::CALLBACK_PATH => "apple",
  }.freeze

  class GoogleStrategy < OmniAuth::Strategies::GoogleOauth2
    prepend ExternalAuthenticationInfrastructureOmniauthGoogleOidcEnforcement
    prepend SettingsSocialLinkOauthPhases
  end

  class AppleStrategy < OmniAuth::Strategies::Apple
    prepend SettingsSocialLinkOauthPhases

    private

    def verify_signature!(id_token, jwk)
      id_token.verify!(jwk, [:RS256])
    rescue JSON::JWT::Exception
      raise CallbackError.new(:id_token_signature_invalid)
    end
  end

  def initialize(app, google_credentials, apple_credentials)
    @app = app
    @strategies = {}
    if google_credentials.all?(&:present?)
      @strategies["google"] = GoogleStrategy.new(
        method(:complete), *google_credentials, name: "google", request_path: START_PATH,
                                                callback_path: BaseAppGoogleRegistrationOauth::CALLBACK_PATH,
                                                scope: "openid", access_type: "online", prompt: "select_account",
                                                pkce: true, skip_info: true,
      )
    end
    return unless apple_credentials.all?(&:present?)

    client_id, team_id, key_id, pem = apple_credentials
    @strategies["apple"] = AppleStrategy.new(
      method(:complete), client_id, "", request_path: START_PATH,
                                        callback_path: BaseAppAppleRegistrationOauth::CALLBACK_PATH,
                                        team_id:, key_id:, pem:, authorized_client_ids: [client_id], pkce: true,
                                        authorize_params: { response_mode: "query", response_type: "code", scope: "" },
    )
  end

  public

  def call(env)
    request = ActionDispatch::Request.new(env)
    origin = Rails.configuration.x.boot_config.fetch(:hosts).auth_service
    return @app.call(env) unless request.host == origin.host && request.ssl?
    return @app.call(env) unless RuntimeRole.serves?("auth/app/base_app_google_callbacks")

    return start(request) if request.post? && request.path == START_PATH

    provider = CALLBACKS[request.path]
    if provider && request.get? && !request.headers["Sec-Purpose"].to_s.match?(/prefetch|prerender/i)
      callback = resume(request, provider)
      return callback if callback
    end

    @app.call(env)
  end

  private

  def start(request)
    return refusal(422) unless request.get_header("HTTP_ORIGIN") == request.base_url

    OmniauthRailsCsrfVerifier.new.verify_form!(request.env)
    binding = request.session[SettingsSocialLinkOauthPhases::BROWSER_BINDING_KEY]
    handoff = SocialLinkHandoffVerifier.call(
      envelope: request.request_parameters["link_handoff"],
      browser_binding: binding,
    )
    admission = SettingsSocialLinkAdmissionOperation.call(handoff:)
    strategy = @strategies[admission.provider]
    provider_flag = ExternalAuthentication::FlipperProviderAvailabilityAdapter::PROVIDER_FEATURE_NAMES.fetch(
      admission.provider,
    )
    unless strategy && FeatureFlags.enabled?(provider_flag)
      destination = SettingsSocialLinkCandidateOperation.call(admission:, outcome: "refused")
      return [303, response_headers.merge("location" => destination), []]
    end

    request.env[SettingsSocialLinkOauthPhases::ADMISSION_KEY] = admission
    strategy.call(request.env)
  rescue ActionController::InvalidCrossOriginRequest
    refusal(422)
  rescue SocialLinkHandoffEnvelopeValue::Invalid, SocialLinkStartMessageValue::Invalid,
         SettingsSocialLinkAdmissionOperation::Refused, SettingsSocialLinkCandidateOperation::Refused
    refusal(400)
  rescue SocialLinkHandoffVerifier::Unavailable, SettingsSocialLinkAdmissionOperation::Unavailable,
         SettingsSocialLinkCandidateOperation::Unavailable
    refusal(503)
  end

  def resume(request, provider)
    state = request.query_parameters["state"]
    return unless state.is_a?(String) && SettingsSocialLinkCallbackCookieValue::STATE_FORMAT.match?(state)

    name = SettingsSocialLinkCallbackCookieValue.name(state)
    cookie = request.cookies[name]
    return unless cookie
    return refusal(400) if request.query_parameters.key?("id_token")

    context = SettingsSocialLinkCallbackCookieValue.open(
      cookie, state:, browser_binding: request.session[SettingsSocialLinkOauthPhases::BROWSER_BINDING_KEY],
    )
    return refusal(400) unless context && context.fetch("provider") == provider

    strategy = @strategies[provider]
    return refusal(503) unless strategy

    request.env[SettingsSocialLinkOauthPhases::ADMISSION_KEY] = SettingsSocialLinkAdmissionOperation::Admission.new(
      attempt_ref: context.fetch("attempt_ref"), flow_id: context.fetch("flow_id"),
      client_ref: context.fetch("client_ref"), provider:, expires_at: Time.iso8601(context.fetch("expires_at")),
    )
    request.env[SettingsSocialLinkOauthPhases::CONTEXT_KEY] = context.fetch("oauth")
    status, headers, body = strategy.call(request.env)
    Rack::Utils.delete_cookie_header!(headers, name, path: "/", secure: true, httponly: true, same_site: :lax)
    [status, headers, body]
  end

  def complete(env)
    admission = env.fetch(SettingsSocialLinkOauthPhases::ADMISSION_KEY)
    provider = admission.provider
    result = ExternalAuthentication::ProviderAdapterFactory.build(
      provider:, audience: ExternalAuthentication::ProviderRegistry.audience(provider),
    ).call(auth_hash: env.fetch("omniauth.auth"), verified_at: Time.current)
    destination = SettingsSocialLinkCandidateOperation.call(
      admission:, outcome: result.verified? ? "verified" : "refused", principal: result.principal,
    )
    [303, response_headers.merge("location" => destination), []]
  rescue SettingsSocialLinkCandidateOperation::Refused
    refusal(400)
  rescue SettingsSocialLinkCandidateOperation::Unavailable
    refusal(503)
  end

  def refusal(status)
    [status, response_headers, [I18n.t("sign.app.authentication.operation_unavailable")]]
  end

  def response_headers
    { "cache-control" => "private, no-store",
      "referrer-policy" => "no-referrer",
      "content-type" => "text/plain; charset=utf-8", }
  end
end
