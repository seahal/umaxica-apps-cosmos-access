# frozen_string_literal: true

require "test_helper"

class AuthStepUpPasskeysTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  STEP_UP_METHODS_BY_REALM = {
    "app" => %w(passkey totp email_otp),
    "org" => %w(passkey),
  }.freeze

  {
    "app" => ["PUBLIC_AUTH_SERVICE_URL", ClientStepUpCeremonyTransaction, ClientAuthCeremonySession],
    "org" => ["PUBLIC_AUTH_STAFF_URL", OperatorStepUpCeremonyTransaction, OperatorAuthCeremonySession],
  }.each do |realm, (host_key, transaction_model, session_model)|
    test "#{realm} step-up passkey requires its own admitted ceremony" do
      host! ENV.fetch(host_key)
      https!

      get "/verification"

      assert_response :bad_request
      assert_no_match(/begin-passkey/, response.body)

      post "/verification/cancellation"

      assert_response :bad_request
      assert_nil response.location

      transaction = transaction_model.create_transaction!(
        actor_ref: PublicId.generate, session_ref: PublicId.generate, required_scope: "oidc_authorization",
        allowed_methods: STEP_UP_METHODS_BY_REALM.fetch(realm),
      )
      _, sid = session_model.rotate_and_admit!(
        admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: transaction.transaction_id,
      )
      cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
      cookies[cookie_name] = sid

      get "/verification"

      assert_response :ok
      assert_includes response.body, "/verification/passkey/options"
      assert_includes response.headers.fetch("Cache-Control"), "no-store"
      assert_select ".registration-methods > li", count: STEP_UP_METHODS_BY_REALM.fetch(realm).size
      assert_select "button.registration-method", count: 1
      assert_no_match(/navigator\.credentials|requestSubmit/, response.body)

      if realm == "app"
        assert_select "form[action='/verification/passkey'][method='post'][data-webauthn-submit='auto-form']" do
          assert_select "input[type='hidden'][name='authenticity_token']", count: 1
        end
        assert_select "#submit-assertion", count: 0
        assert_select "a.registration-method[href='/verification/totp']", count: 1
        assert_select "a.registration-method[href='/verification/email']", count: 1
        assert_includes response.body, I18n.t("sign.step_up.description")
        assert_match(/\.auth-app-body > form :is\(select, input/, response.body)
      else
        assert_select "#submit-assertion[disabled]", count: 1
        assert_select "a.registration-method", count: 0
      end

      post "/verification/passkey/options", headers: { "Accept" => "application/json" }

      assert_response :ok
      assert_predicate response.parsed_body.fetch("challenge_id"), :present?
      assert_equal "required", response.parsed_body.fetch("options").fetch("userVerification")
    end
  end

  test "App step-up shows its available OTP choices when passkey is not allowed" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    transaction = ClientStepUpCeremonyTransaction.create_transaction!(
      actor_ref: PublicId.generate, session_ref: PublicId.generate, required_scope: "oidc_authorization",
      allowed_methods: %w(totp email_otp),
    )
    _, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: transaction.transaction_id,
    )
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    cookies[cookie_name] = sid

    get "/verification"

    assert_response :ok
    assert_select ".registration-methods > li", count: 2
    assert_select "button#begin-passkey", count: 0
    assert_select "#submit-assertion", count: 0
    assert_select "a.registration-method[href='/verification/totp']", count: 1
    assert_select "a.registration-method[href='/verification/email']", count: 1
  end
end
