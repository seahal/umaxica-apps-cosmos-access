# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationAnswersControllerTest < ActionDispatch::IntegrationTest
  test "a registration answer without a bound Auth ceremony is refused before key lookup" do
    host! Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
    https!
    BaseAppEmailRegistrationAnswerVerifier.stub(:new, -> { flunk("unexpected key lookup") }) do
      get "/sign/up/guard/email", params: { h: "fixture-answer" },
                                  headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    end

    assert_response :bad_request
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_nil response.headers["Location"]
  end

  test "a verified Jump return redirects to the same registration path without rt" do
    host! Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
    https!
    result = JumpRtReturnVerifier::Result.new(
      success: true, payload: { "src" => "https://peer.example.test", "jti" => SecureRandom.uuid }, error: nil,
    )

    JumpRtReturnVerifier.stub(:call, result) do
      get "/sign/up/guard/email?h=fixture&rt=mock-return",
          headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    end

    assert_response :see_other
    assert_equal "/sign/up/guard/email?h=fixture", URI(response.location).request_uri
  end
end

class BaseAppDuplicateEmailRegistrationAnswerTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationAnswersController

  test "an existing verified email returns to sign in without recording authentication" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    ceremony = SecureRandom.urlsafe_base64(32)
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "email", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    flow.advance_auth_registration_to_requirements!
    admission_ref = binding.entry_ref
    session[BaseFapiAuthAdmission::SESSION_KEY] = admission_ref
    session[session_key] = {
      "phase" => "awaiting_h2", "method" => "email", "ceremony" => ceremony, "sid_digest" => auth_session.sid_digest,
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
      assert_equal admission_ref, session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY]
      assert_not auth_session.reload.authentication_evidence_recorded?
    end
  end
end
