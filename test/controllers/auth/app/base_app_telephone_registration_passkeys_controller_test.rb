# frozen_string_literal: true

require "test_helper"
require "webauthn/fake_client"

class Auth::App::BaseAppTelephoneRegistrationPasskeysControllerTest < ActionController::TestCase
  self.fixture_table_names = []

  test "a UV-verified attestation is required before submitting a credential to Governance" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    flow = prepare_passkey_flow(binding)
    fb = SignFlowBindingCodec.encode(flow)
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    state_key = BaseAppEmailRegistrationSession::SESSION_KEY
    registration_id = PublicId.generate
    session[state_key] = {
      "phase" => "telephone_passkey",
      "sid_digest" => ceremony.sid_digest,
      "ceremony" => SecureRandom.urlsafe_base64(32),
      "registration_id" => registration_id,
      "user_handle" => SecureRandom.urlsafe_base64(32),
      "deadline" => 2.minutes.from_now.to_i,
    }
    calls = []
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      calls << [operation, attributes]
      ClientAuthApiClient::Result.new(
        status: :verified, reason: nil, claims: { "result" => "completed",
                                                  "sub" => registration_id,
                                                  "authentication_epoch" => 0, },
      )
    end
    config = Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(:app))
    browser = WebAuthn::FakeClient.new(config.origin, encoding: :base64url)

    ClientAuthApiClient.stub(:new, -> { api }) do
      @request.query_string = { fb: }.to_query
      post :create, format: :json
      result = response.parsed_body
      challenge_id = result.fetch("challenge_id")
      challenge = result.fetch("options").fetch("challenge")
      unverified = browser.create(challenge:, user_verified: false)
      @request.query_string = { fb: }.to_query
      patch :update, params: { challenge_id:, attestation_json: JSON.generate(unverified) }

      assert_response :bad_request
      assert_empty calls

      verified = browser.create(challenge:, user_verified: true)
      @request.query_string = { fb: }.to_query
      patch :update, params: { challenge_id:, attestation_json: JSON.generate(verified) }

      assert_response :bad_request
      assert_empty calls

      @request.query_string = { fb: }.to_query
      post :create, format: :json
      result = response.parsed_body
      verified = browser.create(challenge: result.fetch("options").fetch("challenge"), user_verified: true)
      @request.query_string = { fb: }.to_query
      patch :update, params: { challenge_id: result.fetch("challenge_id"), attestation_json: JSON.generate(verified) }

      assert_response :see_other
      assert_redirected_to auth_app_sign_oidc_handoff_path
      assert_nil session[state_key]
      assert_predicate flow.reload, :sign_up_completed?
      assert_equal "passkey", ceremony.reload.authentication_method
      operation, credential = calls.fetch(0)

      assert_equal "registration_credential", operation
      assert_equal registration_id, credential.fetch(:sub)
      assert credential.fetch(:uv)
      assert_predicate credential.fetch(:crd), :present?
    end
  end

  test "registration does not commit when cancellation wins during attestation verification" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    flow = prepare_passkey_flow(binding)
    fb = SignFlowBindingCodec.encode(flow)
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    session[BaseAppEmailRegistrationSession::SESSION_KEY] = {
      "phase" => "telephone_passkey",
      "sid_digest" => ceremony.sid_digest,
      "ceremony" => SecureRandom.urlsafe_base64(32),
      "registration_id" => PublicId.generate,
      "user_handle" => SecureRandom.urlsafe_base64(32),
      "deadline" => 2.minutes.from_now.to_i,
    }
    config = Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(:app))
    browser = WebAuthn::FakeClient.new(config.origin, encoding: :base64url)
    verifier = Webauthn::RegistrationVerifier.method(:verify!)
    verify_then_cancel =
      lambda do |*args, **options, &block|
        verified = verifier.call(*args, **options, &block)
        ClientAuthCeremonySession.find(ceremony.id).cancel!
        verified
      end

    @request.query_string = { fb: }.to_query
    post :create, format: :json
    result = response.parsed_body
    credential = browser.create(challenge: result.fetch("options").fetch("challenge"), user_verified: true)
    Webauthn::RegistrationVerifier.stub(:verify!, verify_then_cancel) do
      ClientAuthApiClient.stub(:new, -> { flunk("cancelled registration must not reach Governance") }) do
        @request.query_string = { fb: }.to_query
        patch :update, params: {
          challenge_id: result.fetch("challenge_id"), attestation_json: JSON.generate(credential),
        }

        assert_response :bad_request
      end
    end

    assert_predicate ceremony.reload, :cancelled?
  end
  private

  def prepare_passkey_flow(binding)
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "telephone", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    flow.advance_auth_registration_to_requirements!
    flow
  end
end
