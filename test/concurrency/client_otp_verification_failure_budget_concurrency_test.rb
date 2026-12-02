# frozen_string_literal: true

require "test_helper"

class ClientOtpVerificationFailureBudgetConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  self.fixture_table_names = []

  # Fixtures are off and nothing rolls this class back, so a prior test's leftover reference rows
  # must not be what makes it pass: install every fixed reference id through the production API.
  setup do
    Rails.application.eager_load!
    ActiveRecord::Base.descendants.each do |model|
      next if model.abstract_class? || !model.respond_to?(:ensure_defaults!)

      model.ensure_defaults!
    end
    [OpAppAuthorityStopCause, OpOrgAuthorityStopCause].each do |model|
      model.insert_missing_fixed_ids!(OpAuthorityStopReference::CAUSES.values)
    end
    [OpAppAuthorityStopParticipantStatus, OpOrgAuthorityStopParticipantStatus].each do |model|
      model.insert_missing_fixed_ids!(OpAuthorityStopReference::PARTICIPANT_STATUSES.values)
    end
    [OpAppAuthorityStopScope, OpOrgAuthorityStopScope].each do |model|
      model.insert_missing_fixed_ids!(OpAuthorityStopReference::SCOPES.values)
    end
  end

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
