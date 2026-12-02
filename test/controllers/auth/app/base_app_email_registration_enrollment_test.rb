# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationEnrollmentTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationPasskeysController

  test "the historic birthdate route refuses retired email enrollment" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "email", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    fb = SignFlowBindingCodec.encode(flow)
    session[session_key] = { "phase" => "enrolling", "sid_digest" => auth_session.sid_digest }

    @request.query_string = { fb: }.to_query
    get :show

    assert_response :bad_request

    @request.query_string = { fb: }.to_query
    patch :update, params: { challenge_id: "fixture", attestation_json: "{}" }

    assert_response :bad_request
    assert_nil response.headers["Location"]
  end
end
