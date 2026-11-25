# frozen_string_literal: true

require "test_helper"

class SettingsSocialLinkBrowserTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  test "only the browser that loaded the Access form can submit its Rails token" do
    origin = Rails.configuration.x.boot_config.fetch(:hosts).auth_service
    path = "/social/link_handoff"
    envelope = "encrypted-handoff-fixture"
    verified_handoff = { "flow_id" => "a" * 21, "attempt_ref" => "b" * 43 }
    previous = ApplicationController.allow_forgery_protection
    ApplicationController.allow_forgery_protection = true
    https!
    host!(origin.host)
    calls = 0
    admission =
      lambda do |handoff:|
        assert_equal "a" * 21, handoff.fetch("flow_id")
        calls += 1
        raise SettingsSocialLinkAdmissionOperation::Unavailable
      end
    SocialLinkHandoffVerifier.stub(:call, verified_handoff) do
      SettingsSocialLinkAdmissionOperation.stub(:call, admission) do
        get(path, params: { link_handoff: envelope, ri: "jp" })

        assert_response :ok
        form = response.parsed_body.at_css("form")
        token = form.at_css('input[name="authenticity_token"]')["value"]
        params = { authenticity_token: token, link_handoff: envelope }
        headers = { "Origin" => origin.to_s, "Sec-Fetch-Site" => "same-origin" }
        other = open_session
        other.https!
        other.host!(origin.host)
        other.post(form["action"], params:, headers:)

        assert_equal 422, other.response.status
        assert_equal 0, calls

        post(form["action"], params:, headers:)

        assert_response :service_unavailable
        assert_equal 1, calls
      end
    end
  ensure
    ApplicationController.allow_forgery_protection = previous
  end
end
