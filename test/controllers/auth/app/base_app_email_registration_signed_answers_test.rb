# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationSignedAnswersTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationAnswersController
  self.fixture_table_names = []

  test "only a bound existing account answer returns to sign in without authentication evidence" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "email", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    flow.advance_auth_registration_to_requirements!
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    ceremony = SecureRandom.urlsafe_base64(32)
    registration = PublicId.generate
    session[session_key] = {
      "phase" => "awaiting_h2", "method" => "email", "sid_digest" => auth_session.sid_digest, "ceremony" => ceremony,
    }
    key = OpenSSL::PKey::RSA.generate(2048)
    jwks = Object.new
    jwks.define_singleton_method(:public_key_for) { |kid:| key.public_key if kid == "fixture-signing-key" }

    BaseRelyingPartyJwksClient.stub(:new, jwks) do
      completion = {
        rto: "start", rsn: "completed", sub: registration, act: registration, rcp: PublicId.generate, mth: "email",
      }
      invalid_answers = [
        sign_answer(key, ceremony: SecureRandom.urlsafe_base64(32), registration:, **completion),
        sign_answer(key, ceremony:, registration:, **completion, aep: -1),
        sign_answer(key, ceremony:, registration:, **completion.merge(rto: "credential")),
      ]
      invalid_answers.each do |answer|
        get :show, params: { h: answer }

        assert_response :bad_request
        assert_equal "awaiting_h2", session.fetch(session_key).fetch("phase")
        assert_not auth_session.reload.authentication_evidence_recorded?
      end

      h2 = sign_answer(key, ceremony:, registration: nil, rto: "start", rsn: "sign_in_instead")
      get :show, params: { h: h2 }

      assert_response :see_other
      assert_redirected_to auth_app_sign_in_path
      assert_nil session[session_key]
      assert_nil session[AuthAppSignFlowBinding::LOCATOR_KEY]
      assert_predicate flow.reload, :sign_up_completed?
      assert binding.registration_sign_in_entry?(session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY])
      assert_not auth_session.reload.authentication_evidence_recorded?

      get :show, params: { h: h2 }

      assert_response :bad_request
    end
  end

  test "a valid email completion with epoch zero hands off to Visa" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "email", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    flow.advance_auth_registration_to_requirements!
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    ceremony = SecureRandom.urlsafe_base64(32)
    registration = PublicId.generate
    session[session_key] = {
      "phase" => "awaiting_h2", "method" => "email", "sid_digest" => auth_session.sid_digest, "ceremony" => ceremony,
    }
    key = OpenSSL::PKey::RSA.generate(2048)
    jwks = Object.new
    jwks.define_singleton_method(:public_key_for) { |kid:| key.public_key if kid == "fixture-signing-key" }

    BaseRelyingPartyJwksClient.stub(:new, jwks) do
      completion = {
        rto: "start", rsn: "completed", sub: registration, act: registration, rcp: PublicId.generate, mth: "email",
      }
      token = sign_answer(key, ceremony:, registration:, **completion, aep: 0)
      get :show, params: { h: token }

      assert_response :see_other
      assert_redirected_to auth_app_sign_oidc_handoff_path
      assert_nil session[session_key]
      assert_nil session[AuthAppSignFlowBinding::LOCATOR_KEY]
      assert_predicate flow.reload, :sign_up_completed?
      assert_equal ["email", registration, 0], auth_session.reload.values_at(
        :authentication_method, :authentication_subject_ref, :authentication_epoch,
      )
    end
  end

  private

  def sign_answer(key, ceremony:, registration:, **claims)
    now = Time.current.to_i
    fields = {
      iss: JumpRtSurface.return_origin("BASE_APP"),
      aud: JumpRtSurface.issuer_origin("AUTH_APP"),
      iat: now,
      exp: now + 120,
      jti: SecureRandom.uuid,
      cer: ceremony,
    }.merge(claims)
    fields[:reg] = registration if registration
    JWT.encode(fields, key, "PS256", { typ: "registration-answer+jwt", kid: "fixture-signing-key" })
  end
end
