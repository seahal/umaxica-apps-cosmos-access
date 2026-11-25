# frozen_string_literal: true

require "test_helper"

class ClientOtpVerificationFailureBudgetTest < ActiveSupport::TestCase
  setup do
    @budget = ClientOtpVerificationFailureBudget.new
    @scope = { purpose: :sign_up, channel: :email, destination_digest: "a" * 64 }
  end

  test "fourth failure is invalid fifth locks sixth stays locked and the deadline never moves" do
    3.times { assert_equal :invalid_code, @budget.verify!(**@scope, valid: false) }
    deadline = row.window_expires_at

    assert_equal :invalid_code, @budget.verify!(**@scope, valid: false)
    assert_equal 4, row.failure_count
    assert_equal :verified, @budget.verify!(**@scope, valid: true)
    assert_equal 4, row.failure_count
    assert_equal :locked, @budget.verify!(**@scope, valid: false)
    assert_equal 5, row.failure_count
    assert_equal :locked, @budget.verify!(**@scope, valid: false)
    assert_equal :locked, @budget.verify!(**@scope, valid: true)
    assert_equal 5, row.failure_count
    assert_equal deadline, row.window_expires_at
    assert_in_delta 15.minutes, row.window_expires_at - row.created_at, 1
  end

  test "a correct code with no failures writes nothing" do
    assert_equal :verified, @budget.verify!(**@scope, valid: true)
    assert_nil row
  end

  test "exhaustion is scoped by channel purpose and destination" do
    5.times { @budget.verify!(**@scope, valid: false) }

    [{ channel: :telephone }, { purpose: :authentication }, { purpose: :credential_registration },
     { purpose: :enforcement_recovery }, { purpose: :withdrawal_reentry },
     { destination_digest: "b" * 64 },].each do |difference|
      assert_equal :verified, @budget.verify!(**@scope.merge(difference), valid: true)
    end
  end

  test "an expired window allows a correct code and restarts the count at one" do
    5.times { @budget.verify!(**@scope, valid: false) }
    # Fixture setup: move the window to the database clock boundary instead of waiting 15 minutes.
    row.update_columns(window_expires_at: ClientOtpVerificationFailure.database_now)

    assert_equal :verified, @budget.verify!(**@scope, valid: true)
    assert_equal :invalid_code, @budget.verify!(**@scope, valid: false)
    assert_equal 1, row.failure_count
    assert_operator row.window_expires_at, :>, ClientOtpVerificationFailure.database_now
  end

  test "a window ending just after now still locks" do
    5.times { @budget.verify!(**@scope, valid: false) }
    row.update_columns(window_expires_at: ClientOtpVerificationFailure.database_now + 1.minute)

    assert_equal :locked, @budget.verify!(**@scope, valid: true)
  end

  test "missing empty malformed scopes and nonboolean comparisons are explicit errors" do
    [nil, "", " ", "a" * 63, "a" * 65, "g" * 64, "A" * 64].each do |digest|
      assert_raises(ArgumentError) { @budget.verify!(**@scope.merge(destination_digest: digest), valid: true) }
    end
    [nil, "email", :sms].each do |channel|
      assert_raises(ArgumentError) { @budget.verify!(**@scope.merge(channel:), valid: true) }
    end
    [nil, "sign_up", :sign_in].each do |purpose|
      assert_raises(ArgumentError) { @budget.verify!(**@scope.merge(purpose:), valid: true) }
    end
    [nil, "true", 0].each do |valid|
      assert_raises(ArgumentError) { @budget.verify!(**@scope, valid:) }
    end
  end

  private

  def row
    ClientOtpVerificationFailure.find_by(
      channel: @scope.fetch(:channel).to_s, purpose: @scope.fetch(:purpose).to_s,
      destination_digest: @scope.fetch(:destination_digest),
    )
  end
end
