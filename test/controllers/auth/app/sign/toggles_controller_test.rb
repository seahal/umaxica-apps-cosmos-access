# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::TogglesControllerTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  test "requires an admitted Auth ceremony and removes the old path" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!

    events = []
    Rails.logger.stub(:info, ->(message = nil, &) { events << message }) do
      post "/sign/toggle", params: { to: "sign_up" }, headers: toggle_headers.merge("Sec-Fetch-Site" => "cross-site")
    end

    assert_response :bad_request
    assert_includes events, JitLogEvent.format(
      "auth.sign_entry_exit.refused", controller: "auth/app/sign/toggles", reason: :fetch_site_not_same_origin,
    )
    post "/sign/toggle", params: { to: "sign_up" }, headers: toggle_headers

    assert_response :gone
    assert_nil response.location
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("https://#{host}/sign/switch", method: :post)
    end
  end

  test "issuing a passkey challenge blocks toggling from sign_in to sign_up" do
    https!
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
    client = OidcClientRegistry.find!("base-app-ww")
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent: "authentication", params: {
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
        response_type: "code",
        prompt: nil,
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest("v" * 43), padding: false),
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

    get "/ceremony", params: { entry_ref: handoff.reference }, headers: navigation

    assert_response :see_other
    binding.reload.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "app", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )

    get "/ceremony", params: { entry_ref: handoff.reference }, headers: navigation

    assert_response :see_other
    follow_redirect!(headers: navigation.dup)

    assert_response :ok
    ceremony_param = Digest::SHA256.hexdigest(handoff.reference)

    TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
      # Account resolution reaches Governance; this test covers toggling, not lookup.
      PasskeySignInIdentityResolverQuery.stub(:new, -> { ->(**) { } }) do
        post "/sign/in/passkey/options",
             params: {
               :ceremony => ceremony_param,
               :identifier_type => "email",
               :email => "user@example.com",
               "cf-turnstile-response" => "fixture-token",
             },
             headers: { "Accept" => "application/json" }
      end
    end

    assert_response :ok

    post "/sign/toggle", params: { to: "sign_up", ceremony: ceremony_param }, headers: toggle_headers

    assert_response :bad_request
    assert_nil response.location
    assert_equal "passkey", binding.association(:sign_in_flows).scope.sole.entry_method
  end

  test "starting Email Sign In closes both entries, toggle and other methods" do
    binding, ceremony, browser_nonce = admit_sign_in_for_toggle!
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    Flipper.enable(:sign_in_available_app)
    email = "entry-#{SecureRandom.hex(8)}@example.test"
    assertion = ClientAuthApiClient::Result.new(status: :verified, claims: { "result" => "not_active" }, reason: nil)
    api = Minitest::Mock.new
    api.expect(:call, assertion, operation: "email_authentication_lookup", attributes: { email: })

    ClientAuthApiClient.stub(:new, -> { api }) do
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        post "/sign/in/email",
             params: { :ceremony => ceremony, :email => email, "cf-turnstile-response" => "fixture-challenge" }
      end
    end

    assert_response :see_other
    step = URI(response.location).request_uri
    flow = binding.association(:sign_in_flows).scope.sole

    assert_predicate flow, :sign_in_primary_pending?
    %w(/sign/in /sign/up /sign/in/passkey/new /sign/in/secret/new /sign/in/email/new).each do |path|
      get path, params: { ceremony: }, headers: navigation

      assert_includes [400, 410], response.status, path
      assert_nil response.location
    end
    post "/sign/toggle", params: { to: "sign_up", ceremony: }, headers: toggle_headers

    assert_response :bad_request
    assert_nil response.location
    assert_predicate flow.reload, :sign_in_primary_pending?
    email_path = URI(step)
    delete "/sign/in/email?#{email_path.query}"

    assert_response :see_other
    cancellation = URI(response.location)

    assert_equal "/oidc/cancellation", cancellation.path
    assert_predicate flow.reload, :sign_in_cancelled?
    get step, headers: navigation

    assert_response :gone
    get "/sign/in", headers: navigation

    assert_response :gone
    assert_rp_cancellation(binding, cancellation, navigation, browser_nonce)
    api.verify
  end

  test "starting Email or Telephone Sign Up refuses entries and stale step reads" do
    { "email" => "signup-#{SecureRandom.hex(8)}@example.test",
      "telephone" => "+819012345678", }.each do |channel, contact|
      reset!
      binding, ceremony, = admit_sign_in_for_toggle!(intent: "sign_up")
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
      Flipper.enable(:sign_up_available_app)
      get "/sign/up", headers: navigation

      assert_response :ok
      assert_select "a[href=?]", "/sign/up/#{channel}/new?ceremony=#{ceremony}"
      proof = response.parsed_body.at_css("script[data-snapshot]")["data-snapshot"]
      history = { "X-Cosmos-Ceremony-History" => proof, "Sec-Fetch-Site" => "same-origin" }
      head "/sign/up", headers: history

      assert_response :no_content
      assert_nil response.headers["Set-Cookie"]
      head "/sign/up", headers: history.merge("X-Cosmos-Ceremony-History" => "0" * 64)

      assert_response :gone
      get "/sign/up/#{channel}/new", params: { ceremony: "0" * 64 }, headers: navigation

      assert_response :gone
      assert_nil response.location
      get "/sign/up/#{channel}/new", params: { ceremony: }, headers: navigation

      assert_response :ok
      assert_select "form[action=?]", "/sign/up/#{channel}?ceremony=#{ceremony}"
      fields = { channel => contact, "confirm_policy" => "1", "cf-turnstile-response" => "fixture-challenge" }
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        post "/sign/up/#{channel}", params: fields.merge("ceremony" => ceremony)
      end

      assert_response :see_other
      old_step = URI(response.location).request_uri
      flow = binding.association(:sign_up_flows).scope.sole
      other = (channel == "email") ? "telephone" : "email"
      %W(/sign/in /sign/up /sign/up/#{channel}/new /sign/up/#{other}/new).each do |path|
        get path, headers: navigation

        assert_includes [400, 410], response.status, path
        assert_nil response.location
      end
      post "/sign/toggle", params: { to: "sign_in", ceremony: }, headers: toggle_headers

      assert_response :bad_request
      assert_nil response.location

      flow.renew_auth_contact_phase!
      get old_step, headers: navigation

      assert_response :gone
      assert_predicate flow.reload, :sign_up_contact_pending?
    end
  end

  test "bound intent selects the correct page and rejects unavailable switches" do
    https!
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    scenarios = [
      ["sign_in", "omitted", :switch_first],
      ["sign_in", "login", :prompt_login],
      ["sign_up", "omitted", :switch_first], ["sign_up", "omitted", :callback_first],
      ["sign_in", "omitted", :callback_first],
    ]
    scenarios.each do |intent, prompt, scenario|
      host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
      client = OidcClientRegistry.find!("base-app-ww")
      transaction = OidcAuthorizationTransactionCoordinator.issue!(
        surface: "app", intent: "authentication", params: {
          client_id: client.client_id,
          redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
          response_type: "code",
          prompt: (prompt == "login") ? prompt : nil,
          scope: "openid",
          state: SecureRandom.urlsafe_base64(32),
          nonce: SecureRandom.urlsafe_base64(32),
          code_challenge: SecureRandom.urlsafe_base64(32),
          code_challenge_method: "S256",
        },
      ).transaction
      ClientOidcParContext.create!(
        transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("client"), realm: "app",
        dpop_jkt: SecureRandom.urlsafe_base64(32), prompt:, max_age: -1,
        browser_digest: SecureRandom.random_bytes(32),
      )
      browser_nonce = SecureRandom.urlsafe_base64(32)
      handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
        transaction:, base_browser_nonce: browser_nonce, base_token: nil, entry_intent: intent,
      )
      binding = ClientAuthAdmissionBinding.includes(:authorization_transaction).find_by!(entry_ref: handoff.reference)
      get "/ceremony", params: { entry_ref: handoff.reference }, headers: navigation

      assert_response :see_other
      binding.reload.confirm_base!(
        base_token: nil,
        browser_digest: AuthAdmissionBinding.browser_digest(
          surface: "app", entry_ref: binding.entry_ref,
          nonce: browser_nonce,
        ),
      )
      get "/ceremony", params: { entry_ref: handoff.reference }, headers: navigation

      own_path, other_path = (intent == "sign_in") ? %w(/sign/in /sign/up) : %w(/sign/up /sign/in)
      other_intent = (intent == "sign_in") ? "sign_up" : "sign_in"

      assert_response :see_other
      assert_equal own_path, URI(response.location).path
      get other_path, headers: navigation

      assert_response :bad_request
      opposite_method_path = (intent == "sign_in") ? "/sign/up/email/new" : "/sign/in/email/new"
      get opposite_method_path, params: { ceremony: Digest::SHA256.hexdigest(handoff.reference) }, headers: navigation

      assert_response :unprocessable_content
      ceremony = ClientAuthCeremonySession.find(binding.reload.admitted_auth_ceremony_session_id)
      if scenario == :switch_first
        assert_only_current_contact_flow_blocks_switch(ceremony, handoff.reference, other_intent)
      end
      if scenario == :prompt_login
        post "/sign/toggle", params: { to: other_intent, ceremony: Digest::SHA256.hexdigest(handoff.reference) },
                             headers: toggle_headers

        assert_response :bad_request
        assert_predicate ceremony.reload, :admitted?
      else
        assert SecurityConsumedJti.consume!(
          purpose: (intent == "sign_up") ? "google_signup_oauth_start" : "apple_login_oauth_start",
          issuer: "https://auth.example.test", jti: ceremony.sid_digest, expires_at: ceremony.expires_at,
        )
        post "/sign/toggle", params: { to: other_intent, ceremony: Digest::SHA256.hexdigest(handoff.reference) },
                             headers: toggle_headers

        assert_response :see_other
        assert_equal "/oidc/toggle", URI(response.location).path
        assert_predicate ceremony.reload, :admitted?
        switch_url = response.location
        if scenario == :callback_first
          assert_callback_wins(switch_url, binding, ceremony, intent, browser_nonce, navigation)
          next
        end

        post "/sign/toggle", params: { to: other_intent, ceremony: Digest::SHA256.hexdigest(handoff.reference) },
                             headers: toggle_headers

        assert_response :see_other
        competing_url = response.location

        assert_switch_and_replay(
          switch_url, competing_url, transaction, binding, ceremony, navigation, browser_nonce,
        )
      end
    end
  end

  test "a missing ceremony cookie is an expiry only once the admission curfew has passed" do
    binding, marker = admit_sign_in_for_toggle!
    cookies.delete(auth_sid_cookie_name)

    events = []
    Rails.logger.stub(:info, ->(message = nil, &) { events << message }) do
      post "/sign/toggle", params: { to: "sign_up", ceremony: marker }, headers: toggle_headers
    end

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable", locale: :ja), response.body
    assert_includes events, JitLogEvent.format(
      "auth.sign_entry_exit.refused", controller: "auth/app/sign/toggles", reason: :ceremony_cookie_missing,
    )

    binding.update_columns(curfew_at: binding.class.database_now - 1.second)
    events.clear
    Rails.logger.stub(:info, ->(message = nil, &) { events << message }) do
      post "/sign/toggle", params: { to: "sign_up", ceremony: marker }, headers: toggle_headers
    end

    assert_response :gone
    assert_equal I18n.t("sign.app.authentication.sign_in_expired", locale: :ja), response.body
    assert_equal "private, no-store", response.headers["Cache-Control"]
    assert_includes events, JitLogEvent.format(
      "auth.sign_entry_exit.refused", controller: "auth/app/sign/toggles", reason: :expired_admission,
    )
  end

  test "sign-in page is safe before expiry and refuses at the database curfew" do
    binding, = admit_sign_in_for_toggle!
    Flipper.enable(:sign_in_available_app)

    deadline = binding.class.database_now + 1.minute
    binding.update_column(:curfew_at, deadline)
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    binding.class.stub(:database_now, deadline - (1.0 / 1_000_000)) do
      get "/sign/in", headers: navigation
    end

    assert_response :ok
    assert_select "a[href^=?]", new_auth_app_sign_in_email_path

    binding.class.stub(:database_now, deadline) do
      get "/sign/in", headers: navigation
    end

    assert_response :gone
    assert_equal I18n.t("sign.app.authentication.sign_in_expired", locale: :ja), response.body
    assert_equal "private, no-store", response.headers["Cache-Control"]
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    assert_includes response.headers.fetch("Content-Security-Policy"), "script-src 'none'"
    assert_nil response.headers["Set-Cookie"]

    binding.class.stub(:database_now, deadline + (1.0 / 1_000_000)) do
      get "/sign/in", headers: navigation
    end

    assert_response :gone
    assert_select "form", count: 0
  end

  test "sign-up page refuses at and after the original database curfew" do
    binding, = admit_sign_in_for_toggle!(intent: "sign_up")
    deadline = binding.class.database_now + 1.minute
    binding.update_column(:curfew_at, deadline)
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    binding.class.stub(:database_now, deadline - (1.0 / 1_000_000)) do
      get "/sign/up", headers: navigation
    end

    assert_response :ok
    assert_select "a[href^=?]", new_auth_app_sign_up_email_path

    binding.class.stub(:database_now, deadline) do
      get "/sign/up", headers: navigation
    end

    assert_response :gone
    assert_equal I18n.t("sign.app.authentication.sign_in_expired", locale: :ja), response.body
    assert_select "form", count: 0

    binding.class.stub(:database_now, deadline + (1.0 / 1_000_000)) do
      get "/sign/up", headers: navigation
    end

    assert_response :gone
    assert_select "form", count: 0
  end

  test "a mismatched Auth SID cookie does not disclose the expired response" do
    binding, = admit_sign_in_for_toggle!
    binding.update_columns(curfew_at: binding.class.database_now - 1.second)
    _other_session, other_sid = ClientAuthCeremonySession.issue!
    cookies[auth_sid_cookie_name] = other_sid

    get "/sign/in", headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    assert_response :unprocessable_content
    assert_equal I18n.t("sign.app.authentication.operation_unavailable", locale: :ja), response.body
    assert_not_includes response.body, I18n.t("sign.app.authentication.sign_in_expired", locale: :ja)
    assert_nil response.location
  end

  test "expired Sign-up OTP submissions do not render the actionable 422 form" do
    binding, = admit_sign_in_for_toggle!(intent: "sign_up")
    ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
    session[BaseAppEmailRegistrationSession::SESSION_KEY] = {
      "phase" => "email_otp",
      "sid_digest" => ceremony.sid_digest,
      "otp_ref" => SecureRandom.uuid,
      "email" => "expired-signup@example.test",
    }
    binding.update_columns(curfew_at: binding.class.database_now - 1.second)

    assert_no_difference "ClientEmailCeremonyTransaction.count" do
      post "/sign/up/email", params: {
        "email" => "expired-signup@example.test",
        "cf-turnstile-response" => "unused-after-expiry",
      }
    end

    assert_response :gone
    assert_equal I18n.t("sign.app.authentication.sign_in_expired", locale: :ja), response.body
    assert_select "input[name='otp_code']", count: 0
    assert_select "form", count: 0
  end

  test "an expired switch cannot create a successor admission" do
    binding, = admit_sign_in_for_toggle!
    ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
    ceremony.cancel!
    binding.update_columns(curfew_at: binding.class.database_now - 1.second)

    assert_no_difference "ClientAuthAdmissionBinding.count" do
      error =
        assert_raises(BaseAuthAdmissionCoordinator::Denied) do
          BaseAuthAdmissionCoordinator.issue_switch_admission!(
            transaction: binding.authorization_transaction,
            source_auth_session: ceremony,
            base_browser_nonce: SecureRandom.urlsafe_base64(32),
            base_token: nil,
            target: "sign_up",
          )
        end

      assert_equal "expired_admission", error.code
    end
    assert_predicate binding.reload, :redeemed?
  end

  test "Visa refuses a prepared switch at the original curfew without a successor" do
    binding, marker, browser_nonce = admit_sign_in_for_toggle!
    ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
    post "/sign/toggle", params: { to: "sign_up", ceremony: marker }, headers: toggle_headers

    assert_response :see_other
    switch_url = URI(response.location)

    assert_equal "/oidc/toggle", switch_url.path
    host!(switch_url.host)

    with_visa_browser_nonce(browser_nonce) do
      binding.class.stub(:database_now, binding.curfew_at) do
        assert_no_difference "ClientAuthAdmissionBinding.count" do
          get switch_url.request_uri, headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
        end
      end
    end

    assert_response :bad_request
    assert_nil response.location
    assert_predicate binding.reload, :redeemed?
    assert_predicate ceremony.reload, :admitted?
  end

  private

  # Any registered App client may toggle; Base was once the only RP and is not special here.
  test "a registered App client other than Base can toggle from sign-in to sign-up" do
    previous_alias = ENV["OIDC_CONFORMANCE_SUITE_ALIAS"]
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "umaxica-visa-app"
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    binding, ceremony_ref, browser_nonce = admit_sign_in_for_toggle!(client_id: "oidf-conformance-1")

    post("/sign/toggle", params: { to: "sign_up", ceremony: ceremony_ref }, headers: toggle_headers)

    assert_response :see_other
    switch_url = URI(response.location)

    assert_equal "/oidc/toggle", switch_url.path
    host!(switch_url.host)
    with_visa_browser_nonce(browser_nonce) { get(switch_url.request_uri, headers: navigation) }

    assert_response :see_other
    assert_equal "/ceremony", URI(response.location).path
    assert_predicate binding.reload, :switched?
  ensure
    previous_alias.nil? ? ENV.delete("OIDC_CONFORMANCE_SUITE_ALIAS") : ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] =
                                                                         previous_alias
  end

  def admit_sign_in_for_toggle!(intent: "sign_in", client_id: "base-app-ww")
    https!
    host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    client = OidcClientRegistry.find!(client_id)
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
      transaction:, base_browser_nonce: browser_nonce, base_token: nil, entry_intent: intent,
    )
    binding = ClientAuthAdmissionBinding.includes(:authorization_transaction).find_by!(entry_ref: handoff.reference)
    get("/ceremony", params: { entry_ref: handoff.reference }, headers: navigation)
    binding.reload.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "app", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )
    get("/ceremony", params: { entry_ref: handoff.reference }, headers: navigation)

    path = (intent == "sign_in") ? "/sign/in" : "/sign/up"

    assert_equal path, URI(response.location).path
    assert_predicate binding.reload, :redeemed?

    [binding, Digest::SHA256.hexdigest(handoff.reference), browser_nonce]
  end

  def assert_rp_cancellation(binding, cancellation, navigation, browser_nonce)
    parent = ClientOidcAuthorizationTransaction.find(binding.authorization_transaction_id)
    host!(cancellation.host)
    with_visa_browser_nonce(browser_nonce) { get(cancellation.request_uri, headers: navigation) }

    assert_response :see_other
    location = URI(response.location)
    expected = URI(parent.redirect_uri)

    assert_equal [expected.scheme, expected.host, expected.path], [location.scheme, location.host, location.path]
    values = URI.decode_www_form(location.query).to_h

    assert_equal "access_denied", values.fetch("error")
    assert_equal parent.state, values.fetch("state")
    assert_not values.key?("code")
  end

  def auth_sid_cookie_name
    cookies.to_hash.keys.find { |name| name.end_with?("auth_sid") } || raise(KeyError, "auth_sid cookie was not issued")
  end

  def assert_only_current_contact_flow_blocks_switch(ceremony, entry_ref, target)
    check_binding = AppSignInPageBindingValue.method(:matches?)
    marker = Digest::SHA256.hexdigest(entry_ref)
    context =
      lambda do |browser_session, received_marker|
        browser_session[Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY] = { "sid_digest" => ceremony.sid_digest }
        check_binding.call(browser_session, received_marker)
      end
    AppSignInPageBindingValue.stub(:matches?, context) do
      post("/sign/toggle", params: { to: target, ceremony: marker }, headers: toggle_headers)
    end

    assert_response :bad_request

    context =
      lambda do |browser_session, received_marker|
        browser_session[Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY] = { "sid_digest" => "old-ceremony" }
        browser_session[BaseAppEmailRegistrationSession::SESSION_KEY] = { "sid_digest" => "old-ceremony" }
        browser_session[Webauthn::ChallengeStore::SESSION_KEY] = { "old-challenge" => { "expires_at" => 10.minutes.from_now.to_i } }
        check_binding.call(browser_session, received_marker)
      end
    AppSignInPageBindingValue.stub(:matches?, context) do
      post("/sign/toggle", params: { to: target, ceremony: marker }, headers: toggle_headers)
    end

    assert_response :see_other
    assert_predicate ceremony.reload, :admitted?
  end

  def assert_switch_and_replay(switch_url, competing_url, transaction, binding, ceremony, navigation, browser_nonce)
    parent = transaction.reload
    original_curfew = binding.curfew_at
    original_parent = parent.attributes
    original_context = ClientOidcParContext.find_by!(transaction_id: parent.id).attributes
    host!(URI(switch_url).host)
    get(URI(switch_url).request_uri, headers: navigation)

    assert_response :bad_request
    assert_predicate ceremony.reload, :admitted?

    with_visa_browser_nonce(browser_nonce) do
      get(URI(switch_url).request_uri, headers: navigation)

      assert_response :see_other
      successor_url = response.location

      assert_equal "/ceremony", URI(successor_url).path
      assert_successor_keeps_curfew!(successor_url, original_curfew)

      assert_predicate ceremony.reload, :cancelled_before_authentication_progress?
      assert_predicate binding.reload, :switched?
      assert_equal original_parent, parent.reload.attributes
      assert_equal original_context, ClientOidcParContext.find_by!(transaction_id: parent.id).attributes

      assert_retries(switch_url, competing_url, successor_url, navigation)
      family = ClientAuthAdmissionBinding.where(authorization_transaction_id: parent.id)

      assert_equal 2, family.count
      assert_equal 1, family.where(status_id: AuthAdmissionBinding::ACTIVE_STATUS_IDS).count
    end
  end

  def assert_callback_wins(switch_url, binding, ceremony, intent, browser_nonce, navigation)
    callback_intent = (intent == "sign_up") ? "signup" : "login"
    BaseAppGoogleRegistrationAdmission.accept_callback!(
      admitted: ceremony, entry_ref: binding.entry_ref, intent: callback_intent,
    ) do |locked_ceremony|
      if callback_intent == "signup"
        store_verified_signup(locked_ceremony)
      else
        locked_ceremony.record_authentication_evidence!(
          method: "apple", subject_ref: PublicId.generate, authentication_epoch: 1,
        )
      end
    end
    host!(URI(switch_url).host)

    with_visa_browser_nonce(browser_nonce) do
      assert_no_difference("ClientAuthAdmissionBinding.count") do
        get(URI(switch_url).request_uri, headers: navigation)
      end
    end

    assert_response :bad_request
    assert_predicate binding.reload, :redeemed?
  end

  def assert_successor_keeps_curfew!(successor_url, original_curfew)
    reference = URI.decode_www_form(URI(successor_url).query).to_h.fetch("entry_ref")
    successor = ClientAuthAdmissionBinding.find_by!(entry_ref: reference)

    assert_equal original_curfew, successor.curfew_at
  end

  def store_verified_signup(ceremony)
    callback = ExternalAuthentication::GoogleProviderAdapter.new(audience: "fixture-client").call(
      auth_hash: OmniAuth::AuthHash.new(provider: "google", uid: "fixture-subject"), verified_at: Time.current,
    )
    IdentitySocialCeremonyCandidateStore.store!(
      surface: "app", operation: "signup", provider: "google", actor_ref: ceremony.sid_digest,
      session_ref: ceremony.sid_digest, transaction_id: ceremony.authorization_transaction_ref,
      callback_result: callback, expires_at: ceremony.expires_at,
    )
  end

  def assert_retries(switch_url, competing_url, successor_url, navigation)
    get(URI(switch_url).request_uri, headers: navigation)

    assert_redirected_to successor_url
    get(URI(competing_url).request_uri, headers: navigation)

    assert_response :bad_request
  end

  def with_visa_browser_nonce(browser_nonce, &)
    coordinator = BaseAuthAdmissionCoordinator
    validate = coordinator.method(:validate_result_browser_binding!)
    issue = coordinator.method(:issue_switch_admission!)
    bound_validation = ->(**fields) { validate.call(**fields, base_browser_nonce: browser_nonce) }
    bound_issuance = ->(**fields) { issue.call(**fields, base_browser_nonce: browser_nonce) }
    coordinator.stub(:validate_result_browser_binding!, bound_validation) do
      coordinator.stub(:issue_switch_admission!, bound_issuance, &)
    end
  end

  def toggle_headers
    { "Origin" => "https://#{host}", "Sec-Fetch-Site" => "same-origin" }
  end
end
