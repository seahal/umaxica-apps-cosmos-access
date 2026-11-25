# frozen_string_literal: true

require "test_helper"

class ClientOtpVerificationFailureBudgetConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  self.fixture_table_names = []

  test "concurrent failures never count past the limit" do
    digest = SecureRandom.hex(32)
    scope = { purpose: :authentication, channel: :email, destination_digest: digest }
    ActiveRecord::Base.connection_handler.clear_active_connections!
    start = Queue.new
    workers =
      Array.new(12) do
        Thread.new do
          start.pop
          ClientOtpVerificationFailureBudget.new.verify!(**scope, valid: false)
        ensure
          # Return the leased connection so the remaining workers fit in the test pool.
          ActiveRecord::Base.connection_handler.clear_active_connections!(:all)
        end
      end
    12.times { start << true }
    outcomes = workers.map(&:value)

    assert_equal 4, outcomes.count(:invalid_code)
    assert_equal 8, outcomes.count(:locked)
    assert_equal 5, ClientOtpVerificationFailure.find_by!(destination_digest: digest).failure_count
  ensure
    ClientOtpVerificationFailure.where(destination_digest: digest).delete_all if digest
  end
end
