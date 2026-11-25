# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationEnrollmentTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationPasskeysController

  test "the historic birthdate route refuses retired email enrollment" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    session[session_key] = { "phase" => "enrolling" }

    @controller.stub(:bound_auth_session, true) do
      get :show

      assert_response :bad_request

      patch :update, params: { challenge_id: "fixture", attestation_json: "{}" }

      assert_response :bad_request
      assert_nil response.headers["Location"]
    end
  end
end
