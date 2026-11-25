# typed: false
# frozen_string_literal: true

require "test_helper"

class DeviceSessionableTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @device = ClientDeviceSession.create!(subject_public_id: "historical-subject")
    @token = ClientToken.create!(
      subject_public_id: @device.subject_public_id, device_session: @device, authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )
  end

  test "active scope returns only active unreleased sessions" do
    active = ClientDeviceSession.create!(
      subject_public_id: "historical-subject", current_refresh_token: @token,
      status_id: DeviceSessionable::STATUS_ACTIVE,
    )
    revoked = ClientDeviceSession.create!(
      subject_public_id: "historical-subject",
      current_refresh_token: @token,
      status_id: DeviceSessionable::STATUS_REVOKED,
      revoked_at: Time.current,
    )

    active_sessions = ClientDeviceSession.active.to_a

    assert_includes active_sessions, active
    assert_not_includes active_sessions, revoked
  end

  test "revoked? is true when status or revoked_at is revoked" do
    active = ClientDeviceSession.new(status_id: DeviceSessionable::STATUS_ACTIVE)
    revoked_by_status = ClientDeviceSession.new(status_id: DeviceSessionable::STATUS_REVOKED)
    revoked_by_time = ClientDeviceSession.new(status_id: DeviceSessionable::STATUS_ACTIVE, revoked_at: Time.current)

    assert_not_predicate active, :revoked?
    assert_predicate revoked_by_status, :revoked?
    assert_predicate revoked_by_time, :revoked?
  end

  test "revoke! persists revoked state and reason without replacing existing revoked_at" do
    revoked_at = 1.hour.ago
    session = ClientDeviceSession.create!(
      subject_public_id: "historical-subject",
      current_refresh_token: @token,
      status_id: DeviceSessionable::STATUS_ACTIVE,
      revoked_at: revoked_at,
    )

    session.revoke!(reason: "manual_review")

    assert_equal DeviceSessionable::STATUS_REVOKED, session.reload.status_id
    assert_equal "manual_review", session.revoke_reason
    assert_equal revoked_at.to_i, session.revoked_at.to_i
  end
end
