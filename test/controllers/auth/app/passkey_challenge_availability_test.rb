# frozen_string_literal: true

require "test_helper"

class Auth::App::PasskeyChallengeAvailabilityTest < ActionController::TestCase
  tests Auth::App::Sign::In::Passkey::OptionsController

  test "an admitted browser cannot obtain a challenge until App sign in is enabled" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    authorization = Struct.new(:oidc_prompt).new("omitted")
    binding = Struct.new(:id, :entry_intent, :admitted_auth_ceremony_session_id, :authorization_transaction).new(
      42, "sign_in", 42, authorization,
    )
    ceremony = Struct.new(:status_id).new(AuthCeremonySession::STATUS_ADMITTED)
    browser_session = { BaseFapiAuthAdmission::SESSION_KEY => SecureRandom.uuid }
    page = AppSignInPageBindingValue.parameters(browser_session)
    @controller.stub(:current_fapi_admission, binding) do
      ClientAuthCeremonySession.stub(:find, ceremony) do
        Flipper.disable(:sign_in_available_app)
        @controller.stub(:issue_challenge!, ->(*) { flunk("issued a challenge during a stop") }) do
          post(:create, params: page, session: browser_session, format: :json)

          assert_response :service_unavailable
        end
        Flipper.enable(:sign_in_available_app)
        post(:create, params: page, session: browser_session, format: :json)

        assert_response :ok
        assert_predicate response.parsed_body.fetch("options").fetch("challenge"), :present?
      end
    end
  ensure
    Flipper.enable(:sign_in_available_app)
  end
end
