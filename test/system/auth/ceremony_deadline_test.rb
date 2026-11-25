# frozen_string_literal: true

require "application_system_test_case"

class AuthCeremonyDeadlineTest < ApplicationSystemTestCase
  self.use_transactional_tests = false

  test "an already open passkey form refuses its next challenge request after curfew" do
    options_controller = Auth::App::Sign::In::Passkey::OptionsController
    @previous_options_forgery_protection = options_controller.allow_forgery_protection
    options_controller.allow_forgery_protection = true
    browser_nonce = SecureRandom.urlsafe_base64(32)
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
    @authorization_transaction_id = transaction.id
    ClientOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("client"), realm: "app",
      dpop_jkt: SecureRandom.urlsafe_base64(32), prompt: "omitted", max_age: -1,
      browser_digest: SecureRandom.random_bytes(32),
    )
    issuance = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil, entry_intent: "sign_in",
    )
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: issuance.reference)
    @admission_binding = binding

    page.driver.with_playwright_page do |browser_page|
      browser_page.context.route(
        "**/ceremony_bindings/*/confirmation",
        lambda do |route|
          route.fulfill(status: 200, content_type: "text/html", body: "<!doctype html><title>Visa handoff</title>")
        end,
      )
    end

    admission_path = "/ceremony_bindings?#{Rack::Utils.build_query(entry_ref: issuance.reference)}"
    admission_request_metadata = {}
    subscriber =
      ActiveSupport::Notifications.subscribe("start_processing.action_controller") do |*notification_arguments|
        payload = notification_arguments.fetch(4)
        next unless payload.fetch(:controller) == "Auth::App::BaseFapiAdmissionsController"

        admission_request_metadata[:mode] = payload.fetch(:headers)["Sec-Fetch-Mode"]
        admission_request_metadata[:destination] = payload.fetch(:headers)["Sec-Fetch-Dest"]
      end
    begin
      visit(admission_path)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    assert_equal "navigate", admission_request_metadata[:mode]
    assert_equal "document", admission_request_metadata[:destination]
    assert_predicate binding.reload, :attached?
    assert_match %r{/ceremony_bindings/[0-9a-f-]+/confirmation}, URI(page.current_url).path
    binding.reload.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "app", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )
    visit(admission_path)

    assert_equal "/sign/in", page.current_path, "status=#{page.status_code} body=#{page.text}"
    click_link I18n.t("sign.app.authentication.new.links.passkey")

    assert_selector "#begin-passkey"
    assert_selector "form[action^='/sign/in/passkey/verification']"
    assert_selector 'script[type="module"][data-auth-ceremony-history-guard]', visible: :all
    guard_status = page.evaluate_async_script(<<~JAVASCRIPT)
      const finish = arguments[0];
      const guard = document.querySelector("script[data-auth-ceremony-history-guard]");
      fetch(guard.src).then(response => finish(response.status));
    JAVASCRIPT
    assert_equal 200, guard_status

    csrf_status = page.evaluate_async_script(<<~JAVASCRIPT)
      const finish = arguments[0];
      const endpoint = document.querySelector("[data-webauthn-options-url]").dataset.webauthnOptionsUrl;
      fetch(endpoint, {
        method: "POST",
        headers: { Accept: "application/json" },
        body: new URLSearchParams({ identifier_type: "email", email: "missing-token@example.test" }),
      }).then(response => finish(response.status));
    JAVASCRIPT
    assert_equal 422, csrf_status

    click_button "begin-passkey"

    assert_selector "[data-webauthn-status]", text: I18n.t("sign.app.authentication.passkey.new.identifier_required")
    assert_button "begin-passkey", disabled: false
    assert_button "submit-assertion", disabled: true

    binding.reload
    deadline = ClientAuthAdmissionBinding.database_now - 1.second
    binding.update_column(:curfew_at, deadline)
    admitted_ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
    admitted_ceremony.update_column(:expires_at, deadline)

    result = page.evaluate_async_script(<<~JAVASCRIPT)
      const finish = arguments[0];
      const token = document.querySelector('form[data-webauthn-submit="form"] input[name="authenticity_token"]').value;
      const endpoint = document.querySelector("[data-webauthn-options-url]").dataset.webauthnOptionsUrl;

      fetch(endpoint, {
        method: "POST",
        headers: { Accept: "application/json", "X-CSRF-Token": token },
        body: new URLSearchParams({ identifier_type: "email", email: "expired@example.test" }),
      }).then(async response => finish(JSON.stringify({
        status: response.status,
        body: await response.text(),
        cacheControl: response.headers.get("Cache-Control"),
        referrerPolicy: response.headers.get("Referrer-Policy"),
        contentSecurityPolicy: response.headers.get("Content-Security-Policy"),
      })));
    JAVASCRIPT
    response = JSON.parse(result)

    assert_equal 410, response.fetch("status")
    assert_equal I18n.t("sign.app.authentication.sign_in_expired", locale: I18n.default_locale), response.fetch("body")
    assert_equal "private, no-store", response.fetch("cacheControl")
    assert_equal "no-referrer", response.fetch("referrerPolicy")
    assert_includes response.fetch("contentSecurityPolicy"), "script-src 'none'"
    assert_not_includes response.fetch("body"), "challenge_id"
    click_button "begin-passkey"

    assert_selector "[data-webauthn-status]", text: I18n.t("sign.app.authentication.operation_unavailable")
    assert_button "begin-passkey", disabled: true
    assert_predicate admitted_ceremony.reload, :admitted?
    assert_nil admitted_ceremony.reload.authentication_event_at
  end

  teardown do
    unless @previous_options_forgery_protection.nil?
      Auth::App::Sign::In::Passkey::OptionsController.allow_forgery_protection = @previous_options_forgery_protection
    end
    next unless @admission_binding

    @admission_binding.reload
    ClientAuthAdmissionBinding.where(id: @admission_binding.id).delete_all
    ceremony_session_ids = [
      @admission_binding.auth_ceremony_session_id,
      @admission_binding.admitted_auth_ceremony_session_id,
    ].compact.uniq
    ClientAuthCeremonySession.where(id: ceremony_session_ids).delete_all
    ClientOidcAuthorizationTransaction
      .includes(
        :visa_social_link_admissions, :visa_sensitive_admissions, :auth_admission_bindings,
        :session_limit_resolution_transactions, :pkce_challenge, { par_context: :par_receipt }, :authorization_code,
      )
      .find(@authorization_transaction_id)
      .destroy!
  end
end
