# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::PasskeysControllerTest < ActionController::TestCase
  test "renders one identifier alongside the passkey button" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    transaction_id = PublicId.generate
    admission = Struct.new(:authorization_transaction).new(Struct.new(:transaction_id).new(transaction_id))

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:passkey_navigation?, true) { get :new }
        end
      end
    end

    assert_response :success
    assert_select "[data-webauthn-mode='assertion']" do
      assert_select "input[name='email'][type='email'][inputmode='email']:not([required])", count: 1
      assert_select "input[name='telephone'][type='tel']:not([required])", count: 1
      assert_select "[data-webauthn-turnstile].cf-turnstile[data-action='signin_passkey']" \
                    "[data-cdata='#{Digest::SHA256.hexdigest(transaction_id)}'][data-sitekey]", count: 1
      assert_select "button[data-webauthn-begin]", count: 1
      assert_select "form[data-webauthn-submit='form'] input[name='authenticity_token'][type='hidden']", count: 1
      assert_select "form[data-webauthn-submit='form'] input[name='challenge_id'][type='hidden']", count: 1
      assert_select "form[data-webauthn-submit='form'] input[name='assertion_json'][type='hidden']", count: 1
      assert_select "form[data-webauthn-submit='form'] button[data-webauthn-result][disabled]", count: 1
    end
    assert_select "script[type='module'][src*='auth/webauthn/entry']", count: 1
    assert_select "script[src='https://challenges.cloudflare.com/turnstile/v0/api.js']", count: 1
    assert_select "script:not([src])", count: 0
  end
end
