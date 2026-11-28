# frozen_string_literal: true

require "test_helper"

class Auth::App::PasskeyChallengeAvailabilityTest < ActionController::TestCase
  tests Auth::App::Sign::In::Passkey::OptionsController

  test "an admitted browser cannot obtain a challenge until App sign in is enabled" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    browser_session = { BaseFapiAuthAdmission::SESSION_KEY => binding.entry_ref }
    page = AppSignInPageBindingValue.parameters(browser_session).merge(
      :identifier_type => "email", :email => "person@example.test", "cf-turnstile-response" => "fixture-token",
    )
    @controller.stub(:current_fapi_admission, binding) do
      Flipper.disable(:sign_in_available_app)
      @controller.stub(:issue_challenge!, ->(*) { flunk("issued a challenge during a stop") }) do
        post(:create, params: page, session: browser_session, format: :json)

        assert_response :service_unavailable
      end
      Flipper.enable(:sign_in_available_app)
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        PasskeySignInIdentityResolverQuery.stub(:new, -> { ->(**) { } }) do
          post(:create, params: page, session: browser_session, format: :json)
        end
      end

      assert_response :ok
      assert_predicate response.parsed_body.fetch("options").fetch("challenge"), :present?
    end
  ensure
    Flipper.enable(:sign_in_available_app)
  end
end
