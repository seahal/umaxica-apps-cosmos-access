# typed: false
# frozen_string_literal: true

require "test_helper"

class AuthPasskeySettingsBrowserBoundaryTest < ActionDispatch::IntegrationTest
  setup do
    @previous_forgery_protection = Auth::App::SettingsPasskeysController.allow_forgery_protection
    Auth::App::SettingsPasskeysController.allow_forgery_protection = true
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!

    @attempt_ref = SecureRandom.urlsafe_base64(32)
    @admission_result = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil,
      claims: {
        "sub" => PublicId.generate,
        "user_handle" => SecureRandom.urlsafe_base64(32),
        "excluded_credentials" => [],
        "deadline" => 2.minutes.from_now.to_i,
      },
    )
    admission_result = @admission_result
    calls = []
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      calls << [operation, attributes]
      raise RuntimeError, "unexpected ClientAuthApiClient operation: #{operation}" unless
        operation == "settings_passkey_admission"

      admission_result
    end

    @origin_headers = {
      "Origin" => "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}",
      "Sec-Fetch-Site" => "same-origin",
      "Accept" => "application/json",
    }
    navigation_headers = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    ClientAuthApiClient.stub(:new, -> { api }) do
      I18n.with_locale(:en) do
        get new_auth_app_verification_registration_passkey_path(attempt_ref: @attempt_ref),
            headers: navigation_headers
      end

      assert_response :success
      admission_form = response.parsed_body.at_css('form[action="/verification/registration/passkey"]')
      @admission_token = admission_form&.at_css('input[name="authenticity_token"]')&.[]("value")

      assert_predicate @admission_token, :present?

      post auth_app_verification_registration_passkey_path,
           params: { attempt_ref: @attempt_ref, authenticity_token: @admission_token },
           headers: @origin_headers.merge("Accept" => "text/html", "REMOTE_ADDR" => "198.51.100.40")

      assert_response :see_other
      assert_equal ["settings_passkey_admission"], calls.map(&:first)

      follow_redirect!(headers: navigation_headers)
    end

    passkey_form = response.parsed_body.at_css('form[data-webauthn-submit="form"]')
    @page_token = passkey_form&.at_css('input[name="authenticity_token"]')&.[]("value")
    @passkey_csp = response.headers.fetch("Content-Security-Policy")

    assert_response :success
    assert_predicate @page_token, :present?
  end

  teardown do
    Auth::App::SettingsPasskeysController.allow_forgery_protection = @previous_forgery_protection
  end

  test "the settings passkey page uses same-origin scripts without a script nonce" do
    assert_response :success
    assert_equal "same-origin", response.headers.fetch("Referrer-Policy")
    assert_predicate @page_token, :present?
    script_policy = @passkey_csp.split(";").find { |directive| directive.strip.start_with?("script-src ") }

    assert_equal "script-src 'self'", script_policy.strip
    assert_no_match(/script-src[^;]*'nonce-/, @passkey_csp)
    assert_match(/style-src[^;]*'nonce-/, @passkey_csp)
    assert_match(/auth\/history_guard/, response.body)
    assert_match(/auth\/webauthn\/entry/, response.body)
  end

  test "options and result reject missing or invalid form and header tokens" do
    assert_predicate @page_token, :present?

    post "/verification/registration/passkey/options", params: {}, headers: @origin_headers.merge(
      "REMOTE_ADDR" => "198.51.100.21",
    )

    assert_response :unprocessable_content

    invalid_form_headers = @origin_headers.merge("REMOTE_ADDR" => "198.51.100.22")
    post "/verification/registration/passkey/options", params: { authenticity_token: "invalid-form-token" },
                                                       headers: invalid_form_headers

    assert_response :unprocessable_content

    post "/verification/registration/passkey/options", params: {}, headers: @origin_headers.merge(
      "X-CSRF-Token" => "invalid-header-token", "REMOTE_ADDR" => "198.51.100.23",
    )

    assert_response :unprocessable_content

    post "/verification/registration/passkey", params: { attestation_json: "{}" }, headers:
      @origin_headers.merge("REMOTE_ADDR" => "198.51.100.24")

    assert_response :unprocessable_content

    post "/verification/registration/passkey", params: { authenticity_token: "invalid-form-token" }, headers:
      @origin_headers.merge("REMOTE_ADDR" => "198.51.100.25")

    assert_response :unprocessable_content

    post "/verification/registration/passkey", params: { attestation_json: "{}" }, headers: @origin_headers.merge(
      "X-CSRF-Token" => "invalid-result-header-token", "REMOTE_ADDR" => "198.51.100.31",
    )

    assert_response :unprocessable_content

    post "/verification/registration/passkey/options", params: {}, headers: @origin_headers.merge(
      "Origin" => "https://untrusted.example", "Sec-Fetch-Site" => "cross-site",
      "X-CSRF-Token" => @page_token, "REMOTE_ADDR" => "198.51.100.32",
    )

    assert_response :unprocessable_content
  end

  test "the page token succeeds in options header and form transports and result form and header" do
    post "/verification/registration/passkey/options", params: {}, headers: @origin_headers.merge(
      "X-CSRF-Token" => @page_token, "REMOTE_ADDR" => "198.51.100.26",
    )

    assert_response :success
    assert_predicate response.parsed_body.fetch("challenge_id"), :present?

    post "/verification/registration/passkey/options", params: { authenticity_token: @page_token }, headers:
      @origin_headers.merge("REMOTE_ADDR" => "198.51.100.27")

    assert_response :success
    assert_predicate response.parsed_body.fetch("challenge_id"), :present?

    post "/verification/registration/passkey", params: {
      authenticity_token: @page_token, challenge_id: "missing", attestation_json: "{}",
    }, headers: @origin_headers.merge("REMOTE_ADDR" => "198.51.100.28")

    assert_response :bad_request

    result_header_headers = @origin_headers.merge(
      "X-CSRF-Token" => @page_token, "REMOTE_ADDR" => "198.51.100.33",
    )
    result_params = { challenge_id: "missing", attestation_json: "{}" }
    post "/verification/registration/passkey", params: result_params, headers: result_header_headers

    assert_response :bad_request
  end

  test "the page token succeeds in the options form transport" do
    post "/verification/registration/passkey/options", params: { authenticity_token: @page_token }, headers:
      @origin_headers.merge("REMOTE_ADDR" => "198.51.100.29")

    assert_response :success
    assert_predicate response.parsed_body.fetch("challenge_id"), :present?
  end

  test "the page token succeeds in the result form transport" do
    post "/verification/registration/passkey", params: {
      authenticity_token: @page_token, challenge_id: "missing", attestation_json: "{}",
    }, headers: @origin_headers.merge("REMOTE_ADDR" => "198.51.100.30")

    assert_response :bad_request
  end
end

class AuthAppSignInPasskeyContentSecurityPolicyTest < ActionController::TestCase
  tests Auth::App::Sign::In::PasskeysController

  test "App passkey screen permits only same-origin scripts" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    admission = Object.new
    sign_in_was_enabled = Flipper.enabled?(:sign_in_available_app)
    Flipper.enable(:sign_in_available_app)

    begin
      @controller.stub(:current_passkey_page?, true) do
        @controller.stub(:current_fapi_admission, admission) do
          @controller.stub(:usable_passkey_admission?, true) do
            @controller.stub(:passkey_navigation?, true) { I18n.with_locale(:en) { get(:new) } }
          end
        end
      end
    ensure
      sign_in_was_enabled ? Flipper.enable(:sign_in_available_app) : Flipper.disable(:sign_in_available_app)
    end

    assert_response :success
    policy = @controller.request.content_security_policy.directives.fetch("script-src")

    assert_equal ["'self'"], policy
    assert_equal %w(style-src style-src-elem), @controller.request.content_security_policy_nonce_directives
  end
end

class AuthOrgSignInPasskeyContentSecurityPolicyTest < ActionController::TestCase
  tests Auth::Org::Sign::In::PasskeysController

  test "Org passkey screen permits only same-origin scripts" do
    @request.host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    @request.env["HTTPS"] = "on"
    admission = Object.new

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:passkey_navigation?, true) { I18n.with_locale(:en) { get :new } }
        end
      end
    end

    assert_response :success
    policy = @controller.request.content_security_policy.directives.fetch("script-src")

    assert_equal ["'self'"], policy
    assert_equal %w(style-src style-src-elem), @controller.request.content_security_policy_nonce_directives
  end
end

class AuthAppStepUpPasskeyContentSecurityPolicyTest < ActionController::TestCase
  tests Auth::App::StepUpPasskeysController

  test "App step-up passkey screen permits only same-origin scripts" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    transaction = ClientStepUpCeremonyTransaction.create_transaction!(
      actor_ref: PublicId.generate, session_ref: PublicId.generate, required_scope: "oidc_authorization",
      allowed_methods: %w(passkey),
    )
    _, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: transaction.transaction_id,
    )
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    @request.cookies[cookie_name] = sid

    I18n.with_locale(:en) { get :show }

    assert_response :success
    assert_equal "same-origin", response.headers.fetch("Referrer-Policy")
    policy = @controller.request.content_security_policy.directives.fetch("script-src")

    assert_equal ["'self'"], policy
    assert_equal %w(style-src style-src-elem), @controller.request.content_security_policy_nonce_directives
  end

  test "App step-up page without passkey allows only its history guard" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    transaction = ClientStepUpCeremonyTransaction.create_transaction!(
      actor_ref: PublicId.generate, session_ref: PublicId.generate, required_scope: "oidc_authorization",
      allowed_methods: %w(totp email_otp),
    )
    _, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: transaction.transaction_id,
    )
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    @request.cookies[cookie_name] = sid

    I18n.with_locale(:en) { get :show }

    assert_response :success
    assert_equal ["'self'"], @controller.request.content_security_policy.directives.fetch("script-src")
    assert_equal %w(style-src style-src-elem), @controller.request.content_security_policy_nonce_directives
    assert_match(/auth\/history_guard/, response.body)
    assert_no_match(/auth\/webauthn\/entry/, response.body)
    assert_select "button#begin-passkey", count: 0
  end
end

class AuthOrgStepUpPasskeyContentSecurityPolicyTest < ActionController::TestCase
  tests Auth::Org::StepUpPasskeysController

  test "Org step-up passkey screen permits only same-origin scripts" do
    @request.host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    @request.env["HTTPS"] = "on"
    transaction = OperatorStepUpCeremonyTransaction.create_transaction!(
      actor_ref: PublicId.generate, session_ref: PublicId.generate, required_scope: "oidc_authorization",
      allowed_methods: %w(passkey),
    )
    _, sid = OperatorAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: transaction.transaction_id,
    )
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    @request.cookies[cookie_name] = sid

    I18n.with_locale(:en) { get :show }

    assert_response :success
    assert_equal "same-origin", response.headers.fetch("Referrer-Policy")
    policy = @controller.request.content_security_policy.directives.fetch("script-src")

    assert_equal ["'self'"], policy
    assert_equal %w(style-src style-src-elem), @controller.request.content_security_policy_nonce_directives
  end
end

class AuthTelephoneSignUpPasskeyContentSecurityPolicyTest < ActionController::TestCase
  tests Auth::App::BaseAppTelephoneRegistrationPasskeysController

  test "telephone sign-up passkey screen permits only same-origin scripts" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"

    nonce = SecureRandom.urlsafe_base64(32)
    client = OidcClientRegistry.find!("base-app-ww")
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent: "authentication", params: {
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
        response_type: "code",
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: SecureRandom.urlsafe_base64(32),
        code_challenge_method: "S256",
      },
    ).transaction
    ClientOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("client"), realm: "app",
      dpop_jkt: SecureRandom.urlsafe_base64(32), prompt: "omitted", max_age: -1,
      browser_digest: SecureRandom.random_bytes(32),
    )
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: nonce, base_token: nil, entry_intent: "sign_up",
    )
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    attached, raw_sid = ClientAuthCeremonySession.issue!(expires_at: binding.curfew_at)
    binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(surface: "app", entry_ref: binding.entry_ref, nonce:),
    )
    BaseAuthAdmissionCoordinator.consume_entry_reference!(
      reference: binding.entry_ref, surface: "app", expected_intent: "sign_up", binding:, raw_auth_sid: raw_sid,
    )
    admitted, admitted_sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
      authorization_transaction_ref: transaction.transaction_id, expires_at: binding.curfew_at,
    )
    binding.redeem!(auth_session: attached, admitted_auth_session: admitted)

    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    session[BaseAppEmailRegistrationSession::SESSION_KEY] = {
      "phase" => "telephone_passkey",
      "sid_digest" => admitted.sid_digest,
      "ceremony" => SecureRandom.urlsafe_base64(32),
      "registration_id" => PublicId.generate,
      "user_handle" => SecureRandom.urlsafe_base64(32),
      "deadline" => 2.minutes.from_now.to_i,
    }
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    @request.cookies[cookie_name] = admitted_sid

    I18n.with_locale(:en) { get :show }

    assert_response :success
    policy = @controller.request.content_security_policy.directives.fetch("script-src")

    assert_equal ["'self'"], policy
    assert_equal %w(style-src style-src-elem), @controller.request.content_security_policy_nonce_directives
  end
end

class AuthNonPasskeyContentSecurityPolicyTest < ActionController::TestCase
  tests Auth::App::BaseAppTelephoneRegistrationBirthdatesController

  test "a non-passkey Auth response keeps its script-free policy" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"

    get :show

    assert_response :bad_request
    assert_equal ["'none'"], @controller.request.content_security_policy.directives.fetch("script-src")
  end
end
