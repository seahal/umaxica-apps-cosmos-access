# frozen_string_literal: true

require "test_helper"
require "timeout"

class BaseAppEmailRegistrationOtpRaceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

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

  setup do
    @destination = "signup-#{SecureRandom.hex(8)}@example.test"
    @binding, @ceremony, @parent = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    @otp = BaseAppEmailRegistrationOtpOperation.new(ceremony: @ceremony)
    @initial = @otp.issue(destination: @destination)
    @initial.update_column(:otp_issued_at, 31.seconds.ago)
    @generation = @initial.otp_generation
  end

  teardown do
    @initial&.destroy!
    @binding&.delete
    @ceremony&.destroy!
    @parent&.delete
  end

  test "a resend blocked on cancellation cannot issue another generation" do
    resend = ->(ceremony) { BaseAppEmailRegistrationOtpOperation.new(ceremony:).issue(destination: @destination) }

    assert_no_enqueued_jobs do
      assert_raises(BaseAppEmailRegistrationOtpOperation::Refused) do
        with_waiting_ceremony_operation(resend) { @ceremony.cancel! }
      end
    end

    assert_predicate @ceremony.reload, :cancelled?
    assert_equal @generation, @initial.reload.otp_generation
    assert_no_delivery_after_cancellation
  end

  test "cancellation waiting on a resend suppresses delivery of both queued generations" do
    cancel = ->(ceremony) { ceremony.cancel! }

    assert_enqueued_jobs 1 do
      with_waiting_ceremony_operation(cancel) { @otp.issue(destination: @destination) }
    end

    assert_predicate @ceremony.reload, :cancelled?
    assert_not_equal @generation, @initial.reload.otp_generation
    assert_no_delivery_after_cancellation
  end

  private

  def with_waiting_ceremony_operation(operation)
    ready = Queue.new
    worker = nil
    BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
      binding: @binding, ceremony_session_id: @ceremony.id,
    ) do
      worker =
        Thread.new do
          OpBaseAppRecord.connection_pool.with_connection do |connection|
            ready << connection.select_value("SELECT pg_backend_pid()").to_i
            operation.call(ClientAuthCeremonySession.find(@ceremony.id))
          end
        rescue BaseAppEmailRegistrationOtpOperation::Refused => e
          e
        end
      pid = Timeout.timeout(5) { ready.pop }
      wait_for_database_lock(pid)
      yield
    end

    result = Timeout.timeout(5) { worker.value }
    raise result if result.is_a?(Exception)

    result
  ensure
    worker&.join(5)
  end

  def wait_for_database_lock(pid)
    Timeout.timeout(5) do
      loop do
        blocked =
          OpBaseAppRecord.uncached do
            OpBaseAppRecord.lease_connection.select_value("SELECT cardinality(pg_blocking_pids(#{Integer(pid)})) > 0")
          end
        break if blocked

        Thread.pass
      end
    end
  end

  def assert_no_delivery_after_cancellation
    Email::App::OtpMailer.stub(:delivery_method, :test) do
      assert_no_difference -> { ActionMailer::Base.deliveries.size } do
        perform_enqueued_jobs(only: OtpMailDeliveryJob)
      end
    end
  end
end
