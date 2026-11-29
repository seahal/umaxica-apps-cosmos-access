# frozen_string_literal: true

require "test_helper"

class ClientFirstTotpEnrollmentTest < ActiveSupport::TestCase
  setup do
    @now = OpBaseAppRecord.database_now
    @enrollment = ClientFirstTotpEnrollment.issue!(
      browser_key: SecureRandom.urlsafe_base64(32), reference: SecureRandom.urlsafe_base64(32),
      ceremony: SecureRandom.hex(32), subject: "fixture-client", expires_at: @now + 5.minutes,
    )
  end

  test "the enrollment spends the setup timestep and preserves the candidate until acknowledged" do
    original = @enrollment.data
    seed = original.fetch("totp_seed")
    timestamp = @now.to_i / 30 * 30

    OpBaseAppRecord.stub(:database_now, @now) do
      assert_equal :ready, @enrollment.confirm_code!(ROTP::TOTP.new(seed).at(@now))
    end
    assert_equal original.merge("totp_at" => timestamp), @enrollment.reload.data
    assert_equal :ready, @enrollment.confirm_code!(nil)
    reference = SecureRandom.hex(32)

    assert @enrollment.acknowledge!(reference)
    assert @enrollment.acknowledge!(reference)
    assert_not @enrollment.acknowledge!(SecureRandom.hex(32))
    assert_equal({ "result_ref" => reference }, @enrollment.reload.data)
  end

  test "five failed attempts lock the candidate across redisplay and subsequent correct codes" do
    seed = @enrollment.data.fetch("totp_seed")

    4.times { assert_equal :invalid_code, @enrollment.confirm_code!([]) }

    assert_equal 4, @enrollment.reload.failures
    assert_equal :unavailable, @enrollment.confirm_code!("")
    assert_equal 5, @enrollment.reload.failures
    assert_equal :unavailable, @enrollment.confirm_code!(ROTP::TOTP.new(seed).now)
    assert_empty @enrollment.reload.data
  end

  test "expiry is exclusive for verification and acknowledgement" do
    deadline = @enrollment.expires_at

    assert @enrollment.live?(now: deadline - 1.second)
    assert_not @enrollment.live?(now: deadline)
    assert_not @enrollment.live?(now: deadline + 1.second)
    @enrollment.update!(expires_at: @now - 1.second)

    assert_equal :unavailable, @enrollment.confirm_code!(ROTP::TOTP.new(@enrollment.data.fetch("totp_seed")).now)
    assert_not @enrollment.acknowledge!(SecureRandom.hex(32))
  end
end
