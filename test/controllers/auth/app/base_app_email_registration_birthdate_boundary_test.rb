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
        [{ birthdate: "2024-03-01" }, { birthdate: "2024-03-02" }, {}, { birthdate: "malformed" }].each do |params|
          patch(:update, params:)

          assert_response :bad_request
          assert_equal "email_verified", session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("phase")
        end
      end
    end
  end
end
