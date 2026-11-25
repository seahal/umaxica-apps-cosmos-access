# typed: false
# frozen_string_literal: true

require "omniauth/strategies/apple"
require_relative "base_app_google_registration_oauth"
require_relative "external_authentication_infrastructure_omniauth_apple_nonce_enforcement"

class BaseAppAppleRegistrationOauth < BaseAppGoogleRegistrationOauth
  START_PATH = "/social/apple/registration"
  LOGIN_PATH = "/social/apple/session"
  CALLBACK_PATH = "/social/apple/callback"

  class Strategy < OmniAuth::Strategies::Apple
    prepend BaseAppGoogleRegistrationOauth::RegistrationPhases

    private

    def verify_signature!(id_token, jwk)
      id_token.verify!(jwk, [:RS256])
    rescue JSON::JWT::Exception
      raise CallbackError.new(:id_token_signature_invalid)
    end
  end

  private

  def build_strategy(app, client_id, team_id, key_id, pem, request_path:)
    Strategy.new(
      app, client_id, "", request_path:, callback_path: CALLBACK_PATH,
                          team_id:, key_id:, pem:, authorized_client_ids: [client_id], pkce: true,
                          authorize_params: { response_mode: "query", response_type: "code", scope: "" },
    )
  end

  def allowed?(request)
    super && (!request.get? || !request.query_parameters.key?("id_token"))
  end
end
