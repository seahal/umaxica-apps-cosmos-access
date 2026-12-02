# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::Passkey::VerificationsControllerTest < ActionController::TestCase
  self.fixture_table_names = []

  test "refuses a verified owner that differs from the challenge identity" do
    flow, ceremony, challenge_id, = prepare_verification("a" * 21)
    result = verified_result("b" * 21)
    authenticator = Object.new
    authenticator.define_singleton_method(:call) { |**| result }

    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { authenticator }) do
      post :create, params: { assertion_json: "{}", challenge_id: }
    end

    assert_response :bad_request
    assert_predicate flow.reload, :sign_in_halted?
    assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
  end

  test "refuses a dummy challenge without checking the credential" do
    flow, ceremony, challenge_id, = prepare_verification("0")

    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { flunk("must not check a credential for a dummy challenge") }) do
      post :create, params: { assertion_json: "{}", challenge_id: }
    end

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
    assert_predicate flow.reload, :sign_in_halted?
    assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
  end

  test "records authentication for the verified owner fixed by the challenge" do
    subject = "a" * 21
    flow, ceremony, challenge_id, challenge = prepare_verification(subject)
    authenticator = Minitest::Mock.new
    authenticator.expect(
      :call, verified_result(subject), [], credential_params: {}, challenge:, expected_subject: subject,
    )

    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { authenticator }) do
      post :create, params: { assertion_json: "{}", challenge_id: }
    end

    assert_response :see_other
    assert_redirected_to auth_app_sign_oidc_handoff_path
    assert_predicate flow.reload, :sign_in_completed?
    assert_equal subject, ceremony.reload.authentication_subject_ref
    authenticator.verify
  end

  { missing: "", invalid: "fb=invalid" }.each do |name, query|
    test "refuses a #{name} query binding without halting the flow" do
      flow, ceremony, challenge_id, = prepare_verification("a" * 21)
      @request.query_string = query

      ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { flunk("must not verify without a signed query binding") }) do
        post :create, params: { assertion_json: "{}", challenge_id:, fb: SignFlowBindingCodec.encode(flow) }
      end

      assert_response :gone
      assert_predicate flow.reload, :sign_in_primary_pending?
      assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
    end
  end

  test "halts the flow on a signed POST for the wrong phase" do
    flow, ceremony, challenge_id, = prepare_verification("a" * 21, phase: "secret_verification")

    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { flunk("must not verify in the wrong phase") }) do
      post :create, params: { assertion_json: "{}", challenge_id: }
    end

    assert_response :gone
    assert_predicate flow.reload, :sign_in_halted?
    assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
  end

  test "does not record a successful result after the flow is halted during verification" do
    subject = "a" * 21
    flow, ceremony, challenge_id, = prepare_verification(subject)
    result = verified_result(subject)
    authenticator = Object.new
    authenticator.define_singleton_method(:call) do |**|
      flow.reload.halt_sign_in!
      result
    end

    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { authenticator }) do
      post :create, params: { assertion_json: "{}", challenge_id: }
    end

    assert_response :gone
    assert_predicate flow.reload, :sign_in_halted?
    assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
  end

  private

  def verified_result(subject)
    ClientAuthPasskeyAuthenticator::Result.new(
      status: :success, subject_ref: subject, authentication_event_at: Time.current,
      authentication_epoch: 1, reason: nil,
    )
  end

  def prepare_verification(subject, phase: "passkey_assertion")
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, _parent, sid = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = sid
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.claim_sign_in_method!(
      method: "passkey", phase:, nonce_digest: Digest::SHA256.hexdigest(nonce),
      now: ClientSignInFlow.database_now, expires_at: binding.curfew_at, registration_reference: nil,
    )
    @request.query_string = { fb: SignFlowBindingCodec.encode(flow) }.to_query
    config = Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(:app))
    challenge = SecureRandom.urlsafe_base64(32)
    id = Webauthn::ChallengeStore.new(session).issue!(
      challenge:, purpose: :authentication, surface: :app, rp_id: config.rp_id, origin: config.origin,
      actor_global_key: "app:#{binding.id}", durable: true, selected_identity_key: "app:#{subject}",
    )
    [flow, ceremony, id, challenge]
  end
end
