# frozen_string_literal: true

require "test_helper"

class AppSocialAvailabilityMatrixTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  %w(google apple).product(%w(registration session)).each do |provider, entry|
    test "#{provider} #{entry} refuses start when either availability flag is off" do
      issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
      middleware = strategy_for(provider)
      provider_flag = ExternalAuthentication::FlipperProviderAvailabilityAdapter::PROVIDER_FEATURE_NAMES.fetch(provider)
      flow_flag = (entry == "registration") ? :sign_up_available_app : :sign_in_available_app
      original = OmniAuth.config.request_validation_phase
      OmniAuth.config.request_validation_phase = ->(_env) { }
      [provider_flag, flow_flag].each do |flag|
        Flipper.disable(flag)
        env = Rack::MockRequest.env_for("#{issuer}/social/#{provider}/#{entry}", method: "POST")
        env["rack.session"] = {}
        SocialAuthCallbackStateStore.stub(:issue!, ->(**) { flunk("issued OAuth state while stopped") }) do
          status, headers, = middleware.call(env)

          assert_equal 503, status
          assert_equal "no-store", headers.fetch("cache-control")
          assert_nil headers["location"]
        end
      ensure
        Flipper.enable(flag)
      end
    ensure
      OmniAuth.config.request_validation_phase = original
    end
  end

  private

  def strategy_for(provider)
    app = ->(_env) { [404, {}, []] }
    return BaseAppGoogleRegistrationOauth.new(app, "fixture-client", "fixture-secret") if provider == "google"

    pem = OpenSSL::PKey::EC.generate("prime256v1").to_pem
    BaseAppAppleRegistrationOauth.new(app, "fixture-client", "fixture-team", "fixture-key", pem)
  end
end
