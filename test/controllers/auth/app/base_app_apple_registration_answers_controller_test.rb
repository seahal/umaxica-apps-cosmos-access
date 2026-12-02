# frozen_string_literal: true

require "test_helper"

class BaseAppAppleRegistrationAnswersControllerTest < ActionController::TestCase
  tests Auth::App::BaseAppAppleRegistrationAnswersController

  test "an Apple answer must match the registration attempt before handing off to Visa" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "apple", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.start_sign_up_social_callback!
    flow.verify_sign_up_contact!
    flow.advance_auth_registration_to_requirements!
    ceremony = SecureRandom.urlsafe_base64(32)
    subject = PublicId.generate
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    session[session_key] = {
      "phase" => "awaiting_h2",
      "method" => "apple",
      "ceremony" => ceremony,
      "sid_digest" => auth_session.sid_digest,
    }
    key = OpenSSL::PKey::RSA.generate(3072)
    jwks = Object.new
    jwks.define_singleton_method(:public_key_for) { |kid:| key.public_key if kid == "fixture" }

    BaseRelyingPartyJwksClient.stub(:new, jwks) do
      get :show, params: { h: signed_answer(key, ceremony:, subject:, method: "email") }

      assert_response :bad_request
      assert_not auth_session.reload.authentication_evidence_recorded?

      other_attempt = signed_answer(key, ceremony: SecureRandom.urlsafe_base64(32), subject:, method: "apple")
      get :show, params: { h: other_attempt }

      assert_response :bad_request
      assert_equal ceremony, session.fetch(session_key).fetch("ceremony")

      token = signed_answer(key, ceremony:, subject:, method: "apple")
      get :show, params: { h: token }

      assert_response :see_other
      assert_redirected_to auth_app_sign_oidc_handoff_path
      assert_nil session[session_key]
      assert_predicate flow.reload, :sign_up_completed?
      assert_equal ["apple", subject, 3], auth_session.reload.values_at(
        :authentication_method, :authentication_subject_ref, :authentication_epoch,
      )
    end
  end

  test "an existing Apple identity returns to sign in without recording authentication" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "apple", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.start_sign_up_social_callback!
    flow.verify_sign_up_contact!
    flow.advance_auth_registration_to_requirements!
    ceremony = SecureRandom.urlsafe_base64(32)
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    admission_ref = binding.entry_ref
    session[BaseFapiAuthAdmission::SESSION_KEY] = admission_ref
    session[session_key] = {
      "phase" => "awaiting_h2", "method" => "apple", "ceremony" => ceremony, "sid_digest" => auth_session.sid_digest,
    }
    key = OpenSSL::PKey::RSA.generate(3072)
    jwks = Object.new
    jwks.define_singleton_method(:public_key_for) { |kid:| key.public_key if kid == "fixture" }
    now = Time.current.to_i
    claims = {
      iss: JumpRtSurface.return_origin("BASE_APP"),
      aud: JumpRtSurface.issuer_origin("AUTH_APP"),
      iat: now,
      exp: now + 120,
      jti: SecureRandom.uuid,
      cer: ceremony,
      rto: "start",
      rsn: "sign_in_instead",
    }
    token = JWT.encode(claims, key, "PS256", { kid: "fixture", typ: "registration-answer+jwt" })

    BaseRelyingPartyJwksClient.stub(:new, jwks) do
      get :show, params: { h: token }

      assert_response :see_other
      assert_redirected_to auth_app_sign_in_path
      assert_nil session[session_key]
      assert_predicate flow.reload, :sign_up_completed?
      assert_equal admission_ref, session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY]
      assert_not auth_session.reload.authentication_evidence_recorded?
    end
  end

  private

  def signed_answer(key, ceremony:, subject:, method:)
    now = Time.current.to_i
    claims = {
      iss: JumpRtSurface.return_origin("BASE_APP"),
      aud: JumpRtSurface.issuer_origin("AUTH_APP"),
      iat: now,
      exp: now + 120,
      jti: SecureRandom.uuid,
      cer: ceremony,
      rto: "start",
      rsn: "completed",
      reg: subject,
      sub: subject,
      act: subject,
      rcp: PublicId.generate,
      mth: method,
      aep: 3,
    }
    JWT.encode(claims, key, "PS256", { kid: "fixture", typ: "registration-answer+jwt" })
  end
end
