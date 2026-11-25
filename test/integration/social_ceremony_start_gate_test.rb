# frozen_string_literal: true

require "test_helper"

class SocialCeremonyStartGateTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  { "google" => :social_ceremony_app_google, "apple" => :social_ceremony_app_apple }.each do |provider, feature|
    [true, false].each do |enabled|
      test "#{provider} rejects missing admission with provider flag #{enabled ? "enabled" : "disabled"}" do
        flag = FeatureFlags::REGISTRY.fetch(feature).name
        previous = Flipper.enabled?(flag)
        availability = %i(sign_in_available_app sign_up_available_app).index_with { |name| Flipper.enabled?(name) }
        enabled ? Flipper.enable(flag) : Flipper.disable(flag)
        Flipper.enable(:sign_in_available_app)
        Flipper.enable(:sign_up_available_app)
        host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
        https!
        before = [ClientSignUpFlow.count, ClientSignInFlow.count, ClientAuthCeremonySession.count]
        { "session" => :gone, "registration" => :bad_request }.each do |flow, missing_admission_status|
          post("/social/#{provider}/#{flow}")

          assert_response(enabled ? missing_admission_status : :service_unavailable)
          assert_includes response.headers.fetch("Cache-Control"), "no-store"
          assert_nil response.location
          assert_equal before, [ClientSignUpFlow.count, ClientSignInFlow.count, ClientAuthCeremonySession.count]
          assert_nil session[:social_ceremony_grant]
          assert_nil session[:social_auth_intent]
        end
      ensure
        previous ? Flipper.enable(flag) : Flipper.disable(flag)
        availability.each { |name, value| value ? Flipper.enable(name) : Flipper.disable(name) }
      end
    end
  end
end
