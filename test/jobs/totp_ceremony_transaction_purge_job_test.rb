# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

class TotpCeremonyTransactionPurgeJobTest < ActiveJob::TestCase
  test "uses the isolated retention queue" do
    assert_equal "retention", TotpCeremonyTransactionPurgeJob.queue_name
  end

  test "calls purger service" do
    call_count = 0

    stub_new =
      -> {
        -> { call_count += 1 }
      }

    IdentityTotpCeremonyTransactionPurger.stub(:new, stub_new) do
      TotpCeremonyTransactionPurgeJob.perform_now
    end

    assert_equal 1, call_count
  end

  test "removes the expired first-enrollment setup key and preserves a live enrollment" do
    now = OpBaseAppRecord.database_now
    expired, live =
      [now, now + 5.minutes].map do |expires_at|
      ClientFirstTotpEnrollment.issue!(
        browser_key: SecureRandom.urlsafe_base64(32), reference: SecureRandom.urlsafe_base64(32),
        ceremony: SecureRandom.hex(32), subject: PublicId.generate, expires_at:,
      )
    end

    TotpCeremonyTransactionPurgeJob.perform_now

    assert_not ClientFirstTotpEnrollment.exists?(expired.id)
    assert ClientFirstTotpEnrollment.exists?(live.id)
  end
end
