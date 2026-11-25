# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class SettingsSocialLinkAdmissionOperationTest < ActiveSupport::TestCase
  test "starts only the provider named by the signed admission for the same flow" do
    handoff = { "attempt_ref" => "a" * 43, "flow_id" => "b" * 21 }
    result = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil,
      claims: { "result" => "admitted",
                "flow" => { "id" => "b" * 21, "version" => 1 },
                "provider" => "apple",
                "sub" => "client",
                "expires_at" => "2026-11-23T10:10:00Z", },
    )
    api = admission_api(handoff, result)
    admission = SettingsSocialLinkAdmissionOperation.call(handoff:, api:)

    assert_equal "apple", admission.provider
    assert_equal "client", admission.client_ref
    assert_equal handoff.fetch("flow_id"), admission.flow_id
    assert_equal Time.utc(2026, 11, 23, 10, 10), admission.expires_at
    assert_mock api

    result.claims.fetch("flow")["id"] = "c" * 21
    api = admission_api(handoff, result)

    assert_raises(SettingsSocialLinkAdmissionOperation::Refused) do
      SettingsSocialLinkAdmissionOperation.call(handoff:, api:)
    end

    assert_mock api
  end

  private

  def admission_api(handoff, result)
    api = Minitest::Mock.new
    api.expect(
      :call, result, [], operation: "settings_social_link_admission",
                         attributes: { attempt_ref: handoff.fetch("attempt_ref") },
    )
    api
  end
end
