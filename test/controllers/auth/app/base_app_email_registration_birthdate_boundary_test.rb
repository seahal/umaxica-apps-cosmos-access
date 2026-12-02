# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationBirthdateBoundaryTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationPasskeysController

  setup do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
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
    @fb = SignFlowBindingCodec.encode(flow)
    session[BaseAppEmailRegistrationSession::SESSION_KEY] = {
      "phase" => "email_verified",
      "sid_digest" => auth_session.sid_digest,
      "email" => "signup@example.test",
      "proved_at" => Time.current.to_i,
    }
  end

  test "yesterday is eligible even when it is leap day" do
    issue_h1 =
      lambda do |birthdate:, **|
        assert_equal Date.new(2024, 2, 29), birthdate
        { "h" => "fixture-envelope", "s" => "fixture-signature" }
      end

    travel_to Time.zone.local(2024, 3, 1, 12) do
      @controller.stub(:redirect_to_jump_url, ->(*, **) { @controller.head(:see_other) }) do
        BaseAppEmailH1Message.stub(:issue, issue_h1) do
          @request.query_string = { fb: @fb }.to_query
          patch :update, params: { birthdate: "2024-02-29" }
        end
      end
    end

    assert_response :see_other
    assert_equal "awaiting_h2", session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("phase")
  end

  test "today tomorrow missing and malformed input cannot issue H1" do
    travel_to Time.zone.local(2024, 3, 1, 12) do
      BaseAppEmailH1Message.stub(:issue, ->(**) { flunk("rejected birthdate reached H1") }) do
        [
          [{ birthdate: "2024-03-01" }, :unprocessable_content],
          [{ birthdate: "2024-03-02" }, :unprocessable_content],
          [{}, :bad_request],
          [{ birthdate: "malformed" }, :bad_request],
        ].each do |params, expected_status|
          @request.query_string = { fb: @fb }.to_query
          patch(:update, params:)

          assert_response expected_status
          assert_equal "email_verified", session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("phase")
        end
      end
    end
  end
end
