# frozen_string_literal: true

require "test_helper"

class BaseAppGoogleRegistrationStepsControllerTest < ActionDispatch::IntegrationTest
  test "existing Google registration URLs refuse requests without a bound candidate" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    headers = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    [auth_app_sign_up_requirements_google_confirmation_path,
     auth_app_sign_up_requirements_google_birthdate_path,].each do |path|
      get(path, headers:)

      assert_response :bad_request
      assert_equal "private, no-store", response.headers.fetch("Cache-Control")
      assert_nil response.location
      form_action = response.headers.fetch("Content-Security-Policy").split(";").map(&:strip)
        .find { |directive| directive.start_with?("form-action ") }.split(/\s+/).drop(1)
      # Visa /oidc/result ends the redirect chain after the birthdate submission.
      assert_includes form_action, OidcIssuer.for_resource_type("client").to_s.chomp("/")
    end
  end
end

class BaseAppSocialRegistrationBoundStepsTest < ActionController::TestCase
  tests Auth::App::BaseAppGoogleRegistrationStepsController
  self.fixture_table_names = []

  %w(google apple).each do |provider|
    test "#{provider} confirmation advances only the current signed page and a stale read does not halt it" do
      @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
      @request.env["HTTPS"] = "on"
      @request.headers["Sec-Fetch-Mode"] = "navigate"
      @request.headers["Sec-Fetch-Dest"] = "document"
      binding, ceremony, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
      @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
      session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
      nonce = SecureRandom.urlsafe_base64(32)
      session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
      flow = binding.sign_up_flows.create!(
        entry_method: provider, step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
        expires_at: binding.curfew_at,
      )
      flow.start_sign_up_social_callback!
      principal = ExternalAuthentication::VerifiedPrincipal.new(
        provider:, subject: "fixture-subject", issuer: "https://provider.example.test",
        audience: "fixture-client", verified_at: Time.current, verification_authority: "fixture",
      )
      candidate = IdentitySocialCeremonyCandidateStore.store!(
        surface: "app", actor_ref: ceremony.sid_digest, session_ref: ceremony.sid_digest,
        transaction_id: ceremony.authorization_transaction_ref, operation: "signup", provider:,
        callback_result: ExternalAuthentication::CallbackResult.verified(principal:), expires_at: ceremony.expires_at,
      )
      session[BaseAppEmailRegistrationSession::SESSION_KEY] = {
        "phase" => "#{provider}_confirmation",
        "method" => provider,
        "sid_digest" => ceremony.sid_digest,
        "candidate_ref" => candidate.ref,
      }
      confirmation = { registration_provider: provider, google_stage: :confirmation }
      fb = SignFlowBindingCodec.encode(flow)
      @request.query_string = { fb: }.to_query
      get :show, params: confirmation

      assert_response :ok
      assert_select "form[action*='fb=']", count: 2

      @request.query_string = { fb: }.to_query
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        patch :update, params: confirmation.merge(
          :confirm_new_social_identity => "1", "cf-turnstile-response" => "fixture-challenge",
        )
      end

      assert_response :see_other
      destination = URI(response.location)

      assert_equal "/sign/up/requirements/#{provider}/birthdate", destination.path
      birthdate_query = destination.query
      envelope = SignFlowBindingCodec.decode(URI.decode_www_form(birthdate_query).to_h.fetch("fb"))

      assert SignFlowBindingCodec.current?(envelope, flow.reload, phase: "contact_verified")

      @request.query_string = { fb: }.to_query
      get :show, params: confirmation

      assert_response :gone
      assert_equal "contact_verified", flow.reload.step

      @request.query_string = birthdate_query
      get :show, params: { registration_provider: provider, google_stage: :birthdate }

      assert_response :ok
      assert_select "form[action*='fb=']", count: 2

      gateway = "https://jump.example.test/"
      redirect = RedirectsTargetResult.ok(kind: :external, source: :test, value: gateway)
      @request.query_string = birthdate_query
      BaseAppEmailH1Message.stub(:issue_social, { "h" => "fixture-envelope", "s" => "fixture-signature" }) do
        JumpRtIssuer.stub(:call, "fixture-ticket") do
          RedirectsJumpGatewayUrl.stub(:call, redirect) do
            patch :update, params: {
              registration_provider: provider, google_stage: :birthdate, birthdate: "1990-01-01",
            }
          end
        end
      end

      assert_response :see_other
      assert_redirected_to gateway
      assert_equal "guardrail", flow.reload.step
      assert_equal candidate.ref, IdentitySocialCeremonyCandidateStore.fetch_consumed!(candidate.ref).ref
      assert_equal "awaiting_h2", session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("phase")

      @request.query_string = birthdate_query
      get :show, params: { registration_provider: provider, google_stage: :birthdate }

      assert_response :gone
      assert_equal "guardrail", flow.reload.step

      @request.query_string = birthdate_query
      patch :update, params: {
        registration_provider: provider, google_stage: :birthdate, birthdate: "1990-01-01",
      }

      assert_response :gone
      assert_predicate flow.reload, :sign_up_halted?
      assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
    end
  end
end
