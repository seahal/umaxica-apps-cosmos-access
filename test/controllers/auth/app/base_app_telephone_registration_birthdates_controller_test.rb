# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppTelephoneRegistrationBirthdatesControllerTest < ActionController::TestCase
  self.fixture_table_names = []

  test "an OTP-confirmed registration starts one pending account and moves to passkey enrollment" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    key = BaseAppEmailRegistrationSession::SESSION_KEY
    state = {
      "phase" => "telephone_verified",
      "sid_digest" => ceremony.sid_digest,
      "telephone" => "+819012345678",
      "proved_at" => Time.current.to_i,
    }
    session[key] = state
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "telephone", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    fb = SignFlowBindingCodec.encode(flow)
    registration_id = PublicId.generate
    result = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil,
      claims: {
        "result" => "started",
        "registration_id" => registration_id,
        "user_handle" => SecureRandom.urlsafe_base64(32),
        "deadline" => 2.minutes.from_now.to_i,
      },
    )
    calls = []
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      calls << [operation, attributes.fetch(:mth), attributes.fetch(:browser_digest)]
      result
    end

    ClientAuthApiClient.stub(:new, -> { api }) do
      @request.query_string = { fb: }.to_query
      patch :update, params: { birthdate: "1990-01-01" }

      assert_response :see_other
      location = URI.parse(response.location)

      assert_equal auth_app_sign_up_requirements_telephone_passkey_path, location.path
      next_fb = URI.decode_www_form(location.query).to_h.fetch("fb")

      assert SignFlowBindingCodec.current?(SignFlowBindingCodec.decode(next_fb), flow.reload, phase: "guardrail")
      assert_equal registration_id, session.fetch(key).fetch("registration_id")
      assert_not session.fetch(key).key?("telephone")

      session[key] = state
      @request.query_string = { fb: }.to_query
      patch :update, params: { birthdate: "1990-01-01" }

      assert_response :gone
      assert_predicate flow.reload, :sign_up_halted?
    end

    assert_equal [["registration_start", "telephone", ceremony.sid_digest]], calls
  end
end
