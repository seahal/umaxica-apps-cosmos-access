# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppGoogleCallbacksControllerTest < ActionController::TestCase
  self.fixture_table_names = []

  setup do
    ClientOidcAuthorizationTransactionStatus.ensure_defaults!
    ClientAuthAdmissionBindingStatus.ensure_defaults!
    ClientAuthCeremonySessionStatus.ensure_defaults!
  end

  %w(google apple).each do |provider|
    test "#{provider} registration callback opens only its own confirmation page" do
      setup_provider_callback(provider)
      ceremony, binding = admit_callback_browser(provider, "signup")
      key = "base_app_#{provider}_registration_oauth"

      ExternalAuthentication::ProviderRegistry.stub(:audience, "fixture-client") do
        get :show, params: { provider: }

        assert_response :see_other
        destination = URI(response.location)

        assert_equal "/sign/up/requirements/#{provider}/confirmation", destination.path
        flow = binding.sign_up_flows.find_by!(entry_method: provider)
        envelope = SignFlowBindingCodec.decode(URI.decode_www_form(destination.query).to_h.fetch("fb"))

        assert SignFlowBindingCodec.current?(envelope, flow, phase: "social_callback")
        assert_equal flow.nonce_digest, Digest::SHA256.hexdigest(session.fetch(AuthAppSignFlowBinding::LOCATOR_KEY))
        assert_nil session[key]
        registration = session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY)
        candidate = IdentitySocialCeremonyCandidateStore.fetch!(registration.fetch("candidate_ref"))

        assert_equal "#{provider}_confirmation", registration.fetch("phase")
        assert_equal provider, candidate.provider
        assert_equal ceremony.authorization_transaction_ref, candidate.transaction_id

        get :show, params: { provider: }

        assert_response :gone
        assert_equal candidate.ref, session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("candidate_ref")
      end
    end

    test "#{provider} callback records the verified Governance account for this sign-in only" do
      setup_provider_callback(provider)
      ceremony, binding = admit_callback_browser(provider, "login")
      key = "base_app_#{provider}_registration_oauth"
      account = PublicId.generate
      calls = []
      api = Object.new
      api.define_singleton_method(:call) do |operation:, attributes:|
        calls << [operation, attributes]
        ClientAuthApiClient::Result.new(
          status: :verified, reason: nil,
          claims: { "result" => "verified", "sub" => account, "authentication_epoch" => 7 },
        )
      end

      ExternalAuthentication::ProviderRegistry.stub(:audience, "fixture-client") do
        ClientAuthApiClient.stub(:new, -> { api }) do
          get :show, params: { provider: }

          assert_response :see_other
          assert_redirected_to auth_app_sign_oidc_handoff_path
          assert_nil session[key]
          assert_nil session[BaseAppEmailRegistrationSession::SESSION_KEY]
          assert_nil session[AuthAppSignFlowBinding::LOCATOR_KEY]
          assert_predicate ClientSignInFlow.find_sole_by(auth_admission_binding_id: binding.id), :sign_in_completed?
          assert_equal [provider, account, 7], ceremony.reload.values_at(
            :authentication_method, :authentication_subject_ref, :authentication_epoch,
          )
          get :show, params: { provider: }

          assert_response :gone
          assert_equal 1, calls.length
          operation, attributes = calls.fetch(0)

          assert_equal "social_authentication", operation
          assert_equal provider, attributes.fetch(:mth)
          assert_equal "fixture-provider-subject", attributes.fetch(:idf)
        end
      end
    end

    test "#{provider} login callback for an unregistered account renders the not-found page" do
      setup_provider_callback(provider)
      ceremony, = admit_callback_browser(provider, "login")
      api = Object.new
      api.define_singleton_method(:call) do |**|
        ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: { "result" => "not_active" })
      end

      ExternalAuthentication::ProviderRegistry.stub(:audience, "fixture-client") do
        ClientAuthApiClient.stub(:new, -> { api }) { get :show, params: { provider: } }
      end

      assert_response :not_found
      assert_equal "text/html", response.media_type
      assert_select ".auth-app-bar", count: 1
      assert_select "main.auth-app-main header h1", text: I18n.t("sign.app.authentication.social_account_not_found")
      assert_select "main.auth-app-main header p", text: I18n.t("sign.app.authentication.social_account_not_found_help")
      assert_select "main.auth-app-main a.auth-app-primary[href=?]", auth_app_sign_in_path,
                    text: I18n.t("sign.app.authentication.social_account_not_found_retry"), count: 1
      assert_select "footer.auth-app-footer", count: 1
      assert_not_predicate ceremony.reload, :authentication_evidence_recorded?

      retry_page = ActionDispatch::Integration::Session.new(Rails.application)
      retry_page.host!(@request.host)
      retry_page.https!
      sid_cookie = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
      admitted_session = session.to_hash.stringify_keys
      admitted_session["session_id"] = SecureRandom.hex(16)
      retry_link = response.parsed_body.at_css("a.auth-app-primary")["href"]
      # Seed the test browser state at the cookie store's decoded-session boundary.
      retry_page.get(
        retry_link,
        headers: {
          "Sec-Fetch-Mode" => "navigate",
          "Sec-Fetch-Dest" => "document",
          "Cookie" => Rack::Utils.build_query(sid_cookie => @request.cookies.fetch(sid_cookie)),
        },
        env: { "action_dispatch.request.unsigned_session_cookie" => admitted_session },
      )

      assert_equal 200, retry_page.response.status
      assert_includes retry_page.response.parsed_body.css("main.auth-app-main a").map { |link| link.text.strip },
                      I18n.t("sign.app.authentication.new.links.passkey")
    end

    test "#{provider} verified but late registration callback cannot touch the switched ceremony" do
      setup_provider_callback(provider)
      ceremony, binding = admit_callback_browser(provider, "signup")
      supply_audience_after_switch =
        lambda do |_provider|
          switch_away(binding, ceremony)
          "fixture-client"
        end

      ExternalAuthentication::ProviderRegistry.stub(:audience, supply_audience_after_switch) do
        assert_no_difference("IdentitySocialCeremonyCandidate.count") { get :show, params: { provider: } }
      end

      assert_response :gone
      assert_empty response.cookies
      assert_nil session[BaseAppEmailRegistrationSession::SESSION_KEY]
      assert_predicate binding.reload, :switched?
    end

    test "#{provider} login callback refused if the switch commits during account lookup" do
      setup_provider_callback(provider)
      ceremony, binding = admit_callback_browser(provider, "login")
      compete = -> { switch_away(binding, ceremony) }
      api = Object.new
      api.define_singleton_method(:call) do |**|
        compete.call
        ClientAuthApiClient::Result.new(
          status: :verified, reason: nil,
          claims: { "result" => "verified", "sub" => PublicId.generate, "authentication_epoch" => 1 },
        )
      end

      ExternalAuthentication::ProviderRegistry.stub(:audience, "fixture-client") do
        ClientAuthApiClient.stub(:new, -> { api }) { get :show, params: { provider: } }
      end

      assert_response :gone
      assert_empty response.cookies
      assert_predicate binding.reload, :switched?
      assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
    end
  end

  private

  def setup_provider_callback(provider)
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    @request.env["omniauth.auth"] = OmniAuth::AuthHash.new(provider:, uid: "fixture-provider-subject")
  end

  def switch_away(binding, ceremony)
    ClientOidcAuthorizationTransaction.find(binding.authorization_transaction_id).with_lock do
      binding.lock!
      ceremony.cancel!
      binding.switch!(auth_session: ceremony)
    end
  end

  def admit_callback_browser(provider, intent)
    client = OidcClientRegistry.find!("base-app-ww")
    parent = OidcAuthorizationTransactionCoordinator.issue!(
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
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction: parent, base_browser_nonce: SecureRandom.urlsafe_base64(32), base_token: nil,
      entry_intent: (intent == "signup") ? "sign_up" : "sign_in",
    )
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    attached, = ClientAuthCeremonySession.issue!
    ceremony, raw_sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: parent.transaction_id,
    )
    binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
    binding.redeem!(auth_session: attached, admitted_auth_session: ceremony)
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    session["base_app_#{provider}_registration_oauth"] =
      BaseAppGoogleRegistrationAdmission.context_for(ceremony, intent:)
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    [ceremony, binding]
  end
end
