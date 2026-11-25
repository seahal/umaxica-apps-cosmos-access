# frozen_string_literal: true

require "test_helper"

class Auth::App::AppSignInHistoryTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  test "old App sign-in pages and form submissions leave the other tab's admission intact" do
    auth_host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    host! auth_host
    https!
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    stale_marker = Digest::SHA256.hexdigest(SecureRandom.urlsafe_base64(32))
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
    browser_nonce = SecureRandom.urlsafe_base64(32)
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil, entry_intent: "sign_in",
    )
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: navigation

    assert_response :see_other

    binding.reload.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "app", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )
    get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: navigation

    assert_response :see_other
    follow_redirect!(headers: navigation)

    assert_response :ok
    history_script_policy = response.headers.fetch("Content-Security-Policy").match(/script-src [^;]+/).to_s

    assert_equal "script-src 'self'", history_script_policy
    assert_select "script[type='module'][data-auth-ceremony-history-guard][src]", count: 1
    assert_select "script:not([src])", count: 0
    proof = response.parsed_body.at_css("script[data-snapshot]")["data-snapshot"]
    history_headers = { "X-Cosmos-Ceremony-History" => proof, "Sec-Fetch-Site" => "same-origin" }
    head "/sign/in", headers: history_headers

    assert_response :no_content
    assert_nil response.headers["Set-Cookie"]

    current_ceremony = ClientAuthCeremonySession.find(binding.reload.admitted_auth_ceremony_session_id)
    assert_no_changes -> { current_ceremony.reload.attributes } do
      head "/sign/in", headers: history_headers.merge("X-Cosmos-Ceremony-History" => stale_marker)
    end

    assert_response :gone
    assert_nil response.headers["Set-Cookie"]

    head "/sign/in", headers: history_headers.merge("Sec-Fetch-Site" => "cross-site")

    assert_response :gone
    assert_nil response.headers["Set-Cookie"]

    get "/sign/in", headers: navigation

    assert_response :ok
    newer_passkey = css_select("a[href^='/sign/in/passkey/new?']").first["href"]
    get newer_passkey, headers: navigation
    page_token = response.parsed_body.at_css("form[data-webauthn-submit] input[name=authenticity_token]")["value"]
    ceremony = ClientAuthCeremonySession.find(binding.reload.admitted_auth_ceremony_session_id)
    form_navigation = navigation.merge("Origin" => "https://#{auth_host}", "Sec-Fetch-Site" => "same-origin")
    endpoints = {
      get: %w(/sign/in/passkey/new /sign/in/email/new /sign/in/email/edit /sign/in/secret/new),
      post: %w(/sign/in/passkey/options /sign/in/passkey/verification /sign/in/email /sign/in/secret
               /sign/cancellation /sign/toggle),
      patch: %w(/sign/in/email),
      delete: %w(/sign/in/email),
    }

    assert_no_changes -> { ceremony.reload.attributes } do
      assert_no_changes -> { [SecurityConsumedJti.count, ClientEmailCeremonyTransaction.count] } do
        endpoints.each do |method, paths|
          paths.each do |path|
            params = { ceremony: stale_marker }
            params[:authenticity_token] = page_token if path.start_with?("/sign/in/passkey/")
            process(method, path, params:, headers: (method == :get) ? navigation : form_navigation)

            assert_response :gone, "#{method} #{path}"
            assert_equal "text/plain", response.media_type, "#{method} #{path}"
            assert_equal "この操作はできません", response.body
            assert_nil response.location
            assert_nil response.headers["Set-Cookie"]
          end
        end
      end
    end
    get newer_passkey, headers: navigation

    assert_response :ok
    assert(
      response.body.include?(I18n.t("sign.app.authentication.passkey.new.checking")) &&
      response.body.match?(/<button\b[^>]*id="submit-assertion"[^>]*disabled/) &&
      !response.body.match?(/navigator\.credentials|requestSubmit/),
      "passkey sign-in must show translated status and keep the confirm button for normal form submission",
    )
    assert_predicate ceremony.reload, :admitted?

    ceremony.record_authentication_evidence!(method: "passkey", subject_ref: PublicId.generate, authentication_epoch: 0)
    ceremony.complete!
    head "/sign/in", headers: history_headers

    assert_response :gone
    assert_nil response.headers["Set-Cookie"]
    get newer_passkey, headers: navigation

    assert_response :gone
    assert_equal "text/plain", response.media_type
    assert_equal "この操作はできません", response.body
    assert_nil response.location
  end
end
