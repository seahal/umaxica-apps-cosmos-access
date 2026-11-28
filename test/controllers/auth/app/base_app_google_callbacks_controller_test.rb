# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppGoogleCallbacksControllerTest < ActionController::TestCase
  %w(google apple).each do |provider|
    test "#{provider} registration callback opens only its own confirmation page" do
      setup_provider_callback(provider)
      ceremony, = admit_callback_browser(provider, "signup")
      key = "base_app_#{provider}_registration_oauth"

      ExternalAuthentication::ProviderRegistry.stub(:audience, "fixture-client") do
        get :show, params: { provider: }

        assert_response :see_other
        assert_redirected_to "/sign/up/requirements/#{provider}/confirmation"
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
      ceremony, = admit_callback_browser(provider, "login")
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
