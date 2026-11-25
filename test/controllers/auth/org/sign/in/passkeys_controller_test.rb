# frozen_string_literal: true

require "test_helper"

class Auth::Org::Sign::In::PasskeysControllerTest < ActionController::TestCase
  test "uses the Org refusal copy when no admitted ceremony is present" do
    @request.host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    @request.env["HTTPS"] = "on"

    @controller.stub(:passkey_navigation?, true) { get :new }

    assert_response :bad_request
    assert_equal I18n.t("sign.org.authentication.operation_unavailable"), response.body
    assert_not_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
  end

  test "renders the Org page without an identifier" do
    @request.host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    @request.env["HTTPS"] = "on"
    admission = Object.new

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:passkey_navigation?, true) { get :new }
        end
      end
    end

    assert_response :success
    assert_select "h1", text: I18n.t("sign.org.authentication.passkey.new.page_title")
    assert_select ".auth-app-description", text: I18n.t("sign.org.authentication.passkey.new.description")
    assert_select "[data-webauthn-mode='assertion']" do
      assert_select "input[name='email'], input[name='telephone']", count: 0
      assert_select "button[data-webauthn-begin]", count: 1
      assert_select "form[data-webauthn-submit='form'] input[name='authenticity_token'][type='hidden']", count: 1
      assert_select "form[data-webauthn-submit='form'] input[name='assertion_json'][type='hidden']", count: 1
    end
    assert_select "script[type='module'][src*='auth/webauthn/entry']", count: 1
    assert_select "script:not([src])", count: 0
  end
end
