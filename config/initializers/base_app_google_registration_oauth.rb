# frozen_string_literal: true

require Rails.root.join("lib/base_app_google_registration_oauth").to_s
require Rails.root.join("app/adapters/omniauth_rails_csrf_verifier").to_s

google_id = Rails.app.creds.option(:OMNI_AUTH_GOOGLE_APP_CLIENT_ID)
google_secret = Rails.app.creds.option(:OMNI_AUTH_GOOGLE_APP_CLIENT_SECRET)
if google_id.present? && google_secret.present?
  OmniAuth.config.allowed_request_methods = [:post]
  OmniAuth.config.request_validation_phase = OmniauthRailsCsrfVerifier.new
  Rails.application.config.middleware.use(BaseAppGoogleRegistrationOauth, google_id, google_secret)
end

require Rails.root.join("lib/base_app_apple_registration_oauth").to_s

apple_credentials =
  %i(
    OMNI_AUTH_APPLE_CLIENT_ID OMNI_AUTH_APPLE_TEAM_ID OMNI_AUTH_APPLE_KEY_ID OMNI_AUTH_APPLE_PRIVATE_KEY
  ).map { |key| Rails.app.creds.option(key) }
if apple_credentials.all?(&:present?)
  OmniAuth.config.allowed_request_methods = [:post]
  OmniAuth.config.request_validation_phase = OmniauthRailsCsrfVerifier.new
  Rails.application.config.middleware.use(BaseAppAppleRegistrationOauth, *apple_credentials)
end

require Rails.root.join("lib/settings_social_link_oauth").to_s
Rails.application.config.middleware.insert_before(
  BaseAppGoogleRegistrationOauth, SettingsSocialLinkOauth, [google_id, google_secret], apple_credentials,
) if google_id.present? && google_secret.present?
if !(google_id.present? && google_secret.present?) && apple_credentials.all?(&:present?)
  Rails.application.config.middleware.insert_before(
    BaseAppAppleRegistrationOauth, SettingsSocialLinkOauth, [google_id, google_secret], apple_credentials,
  )
end
