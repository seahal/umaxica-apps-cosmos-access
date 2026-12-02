# frozen_string_literal: true

require "test_helper"

module AppSignMethodAvailabilitySupport
  extend ActiveSupport::Concern

  included do
    setup do
      @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
      @request.env["HTTPS"] = "on"
      @request.env["HTTP_SEC_FETCH_MODE"] = "navigate"
      @request.env["HTTP_SEC_FETCH_DEST"] = "document"
    end
  end

  private

  def assert_registration_form_stopped(flag, intent:)
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent:)
    browser_session = { BaseFapiAuthAdmission::SESSION_KEY => binding.entry_ref }
    page = AppSignInPageBindingValue.parameters(browser_session)
    Flipper.disable(flag)
    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          get(:new, params: page, session: browser_session)

          assert_response :service_unavailable
          assert_select "form", count: 0

          post(:create, params: page, session: browser_session)

          assert_response :service_unavailable
        end
      end
    end
  ensure
    Flipper.enable(flag)
  end
end

class AppEmailRegistrationAvailabilityTest < ActionController::TestCase
  include AppSignMethodAvailabilitySupport

  tests Auth::App::BaseAppEmailRegistrationsController

  test "email registration refuses a fresh form and submission when App sign-up is stopped" do
    assert_registration_form_stopped(:sign_up_available_app, intent: "sign_up")
  end
end

class AppTelephoneRegistrationAvailabilityTest < ActionController::TestCase
  include AppSignMethodAvailabilitySupport

  tests Auth::App::BaseAppTelephoneRegistrationsController

  test "telephone registration refuses a fresh form and submission when App sign-up is stopped" do
    assert_registration_form_stopped(:sign_up_available_app, intent: "sign_up")
  end
end

class AppEmailLoginAvailabilityTest < ActionController::TestCase
  include AppSignMethodAvailabilitySupport

  tests Auth::App::BaseAppEmailSignInsController

  test "email login refuses a fresh form and submission when App sign-in is stopped" do
    assert_registration_form_stopped(:sign_in_available_app, intent: "sign_in")
  end
end

class AppPasskeyLoginAvailabilityTest < ActionController::TestCase
  include AppSignMethodAvailabilitySupport

  tests Auth::App::Sign::In::PasskeysController

  test "passkey login refuses a fresh form when App sign-in is stopped" do
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    browser_session = { BaseFapiAuthAdmission::SESSION_KEY => binding.entry_ref }
    Flipper.disable(:sign_in_available_app)
    @controller.stub(:current_fapi_admission, binding) do
      ClientAuthCeremonySession.stub(:find, ceremony) do
        get(:new, params: AppSignInPageBindingValue.parameters(browser_session), session: browser_session)

        assert_response :service_unavailable
        assert_select "form", count: 0
      end
    end
  ensure
    Flipper.enable(:sign_in_available_app)
  end
end
