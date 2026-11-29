# frozen_string_literal: true

require "test_helper"
require "webauthn/fake_client"

class Auth::App::SettingsPasskeysControllerTest < ActionController::TestCase
  setup do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
  end

  test "registration admission page renders without inline script or an import map" do
    @request.headers["Accept"] = "text/html"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"

    get :new, params: { attempt_ref: SecureRandom.urlsafe_base64(32) }, format: :html

    assert_response :success
    assert_select "script[type=importmap]", count: 0
    assert_select "script:not([src])", count: 0
    assert_no_match(/navigator\.credentials|requestSubmit/, response.body)
  end

  test "settings registration verifies UV and returns the Governance completion reference" do
    state = {
      "sub" => PublicId.generate,
      "user_handle" => SecureRandom.urlsafe_base64(32),
      "excluded_credentials" => Array.new(6) { SecureRandom.urlsafe_base64(1023) },
      "reference" => SecureRandom.urlsafe_base64(32),
      "ceremony" => SecureRandom.hex(32),
      "deadline" => 2.minutes.from_now.to_i,
    }
    browser_key = SecureRandom.urlsafe_base64(32)
    ClientSettingsPasskeyEnrollment.create!(
      browser_digest: Digest::SHA256.hexdigest(browser_key), payload: JSON.generate(state),
      expires_at: Time.zone.at(state.fetch("deadline")),
    )
    session[Auth::App::SettingsPasskeysController::SESSION_KEY] = browser_key
    config = Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(:app))
    browser = WebAuthn::FakeClient.new(config.origin, encoding: :base64url)
    calls = []
    result_ref = SecureRandom.hex(32)
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      calls << [operation, attributes]
      if calls.one?
        next ClientAuthApiClient::Result.new(status: :unavailable, reason: "fixture", claims: nil)
      end

      ClientAuthApiClient::Result.new(
        status: :verified, reason: nil, claims: { "result" => "candidate_received", "result_ref" => result_ref },
      )
    end

    ClientAuthApiClient.stub(:new, -> { api }) do
      post :options, format: :json

      assert_response :success
      options = response.parsed_body
      challenge = options.fetch("options").fetch("challenge")
      excluded = options.fetch("options").fetch("excludeCredentials")

      assert_equal state.fetch("excluded_credentials"), excluded.map { |key| key.fetch("id") }

      unverified = browser.create(challenge:, user_verified: false)
      post :create,
           params: { challenge_id: options.fetch("challenge_id"), attestation_json: JSON.generate(unverified) },
           format: :html

      assert_response :bad_request
      assert_empty calls

      post :options, format: :json
      options = response.parsed_body
      verified = browser.create(challenge: options.fetch("options").fetch("challenge"), user_verified: true)
      post :create,
           params: { challenge_id: options.fetch("challenge_id"), attestation_json: JSON.generate(verified) },
           format: :html

      assert_response :service_unavailable

      post :create, format: :html

      assert_equal 2, calls.size
      assert_equal calls.first, calls.last
      assert_redirected_to "#{JumpRtSurface.return_origin("BASE_APP")}/identity/passkey/enrollment/completion?" \
                           "result_ref=#{result_ref}", status: :see_other
      assert_nil session[Auth::App::SettingsPasskeysController::SESSION_KEY]
      operation, attributes = calls.first

      assert_equal "settings_passkey_candidate", operation
      assert_equal state.fetch("sub"), attributes.fetch("sub")
      assert_equal state.fetch("ceremony"), attributes.fetch("cer")
      assert attributes.fetch("uv")
      assert_predicate attributes.fetch("crd"), :present?
    end
  end

  test "registration cancellation route keeps the App endpoint contract" do
    route = Rails.application.routes.recognize_path(
      "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}/verification/registration/passkey/cancellation",
      method: :post,
    )

    assert_equal "auth/app/settings_passkeys", route.fetch(:controller)
    assert_equal "cancel", route.fetch(:action)
  end

  test "registration cancellation discards its enrollment and candidate and returns an RP error" do
    enrollment, candidate = create_enrollment_with_candidate

    post :cancel, params: { ri: "us" }

    assert_response :see_other
    assert_redirected_to(
      "#{JumpRtSurface.return_origin("BASE_APP")}/identity/passkey/enrollment/completion?error=access_denied&ri=us",
    )
    assert_nil session[Auth::App::SettingsPasskeysController::SESSION_KEY]
    assert_not ClientSettingsPasskeyEnrollment.exists?(enrollment.id)
    assert_not ClientSettingsPasskeyCandidate.exists?(candidate.id)
  end

  test "registration cancellation from the admission page returns an RP error without an enrollment" do
    post :cancel, params: { attempt_ref: SecureRandom.urlsafe_base64(32), ri: "jp" }

    assert_response :see_other
    assert_redirected_to(
      "#{JumpRtSurface.return_origin("BASE_APP")}/identity/passkey/enrollment/completion?error=access_denied&ri=jp",
    )
  end

  test "registration cancellation with an attempt reference still discards a bound enrollment" do
    enrollment, = create_enrollment

    post :cancel, params: { attempt_ref: SecureRandom.urlsafe_base64(32) }

    assert_response :see_other
    assert_not ClientSettingsPasskeyEnrollment.exists?(enrollment.id)
  end

  test "registration cancellation from the admission page refuses a malformed attempt reference" do
    post :cancel, params: { attempt_ref: "short" }

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
  end

  test "registration admission page posts its attempt reference with the cancellation" do
    reference = SecureRandom.urlsafe_base64(32)
    @request.headers["Accept"] = "text/html"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"

    get :new, params: { attempt_ref: reference }, format: :html

    assert_response :success
    assert_select "form[action*='/verification/registration/passkey/cancellation'] input[name=attempt_ref][value=?]",
                  reference
  end

  test "registration cancellation refuses when the browser binding has no enrollment" do
    session[Auth::App::SettingsPasskeysController::SESSION_KEY] = SecureRandom.urlsafe_base64(32)

    post :cancel

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
    assert_nil session[Auth::App::SettingsPasskeysController::SESSION_KEY]
  end

  test "registration cancellation refuses an expired enrollment" do
    create_enrollment(expires_at: 1.minute.ago)

    post :cancel

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
    assert_nil session[Auth::App::SettingsPasskeysController::SESSION_KEY]
    assert_equal 1, ClientSettingsPasskeyEnrollment.count
  end

  test "registration cancellation refuses a repeated request" do
    enrollment, = create_enrollment

    post :cancel

    assert_response :see_other
    assert_not ClientSettingsPasskeyEnrollment.exists?(enrollment.id)

    post :cancel

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
  end

  private

  def create_enrollment(expires_at: 2.minutes.from_now)
    browser_key = SecureRandom.urlsafe_base64(32)
    enrollment = ClientSettingsPasskeyEnrollment.create!(
      browser_digest: Digest::SHA256.hexdigest(browser_key),
      payload: JSON.generate("reference" => SecureRandom.urlsafe_base64(32)),
      expires_at:,
    )
    session[Auth::App::SettingsPasskeysController::SESSION_KEY] = browser_key
    enrollment
  end

  def create_enrollment_with_candidate
    enrollment = create_enrollment
    candidate = ClientSettingsPasskeyCandidate.create!(
      enrollment:,
      payload: JSON.generate("credential" => SecureRandom.urlsafe_base64(32)),
    )
    [enrollment, candidate]
  end
end
