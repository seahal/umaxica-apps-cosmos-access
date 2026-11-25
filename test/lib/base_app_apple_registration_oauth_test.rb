# frozen_string_literal: true

require "test_helper"

class BaseAppAppleRegistrationOauthTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "an admitted sign in starts with PKCE, nonce and a durable one-time state" do
    admission, = ClientAuthCeremonySession.issue!(expires_at: 2.minutes.from_now)
    admission.admit!(admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate)
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    app = ->(_env) { [404, {}, []] }
    pem = OpenSSL::PKey::EC.generate("prime256v1").to_pem
    middleware = BaseAppAppleRegistrationOauth.new(app, "fixture-client", "fixture-team", "fixture-key", pem)
    session = { BaseFapiAuthAdmission::SESSION_KEY => SecureRandom.urlsafe_base64(32) }
    query = URI.encode_www_form(AppSignInPageBindingValue.parameters(session))
    env = Rack::MockRequest.env_for("#{issuer}/social/apple/session?#{query}", method: "POST")
    env["rack.session"] = session
    previous = OmniAuth.config.request_validation_phase
    OmniAuth.config.request_validation_phase = ->(_env) { }
    redirected_state = nil
    issued_intents = []
    record_state =
      lambda do |state:, provider:, intent:|
        assert_equal "apple", provider
        issued_intents << intent
        @issued_state = state
        true
      end

    BaseAppGoogleRegistrationAdmission.stub(:resolve!, admission) do
      SocialAuthCallbackStateStore.stub(:issue!, record_state) do
        status, headers, = middleware.call(env)

        assert_equal 303, status
        target = URI(headers.fetch("location"))

        assert_equal "appleid.apple.com", target.host
        parameters = URI.decode_www_form(target.query).to_h
        redirected_state = parameters.fetch("state")

        assert_equal "#{issuer}/social/apple/callback", parameters.fetch("redirect_uri")
        assert_equal "query", parameters.fetch("response_mode")
        assert_equal "S256", parameters.fetch("code_challenge_method")
        assert_predicate parameters.fetch("nonce"), :present?
        assert_equal @issued_state, redirected_state
        assert_equal 410, middleware.call(env).first

        registration = Rack::MockRequest.env_for("#{issuer}/social/apple/registration", method: "POST")
        registration["rack.session"] = env.fetch("rack.session")

        assert_equal 303, middleware.call(registration).first
      end
    end

    assert_equal %w(login signup), issued_intents
  ensure
    OmniAuth.config.request_validation_phase = previous
  end
end
