# frozen_string_literal: true

require "test_helper"
require "timeout"

class AuthAppSignMethodStartRaceTest < ActiveSupport::TestCase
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

  teardown do
    if @binding
      ClientSignInFlow.where(auth_admission_binding_id: @binding.id).delete_all
      ClientSignUpFlow.where(auth_admission_binding_id: @binding.id).delete_all
      @binding.delete
    end
    @ceremony&.destroy!
    @parent&.delete
  end

  test "only one concurrently submitted Sign Up method claims an admission" do
    admit("sign_up")
    race_method_claims(
      ->(binding, now) { claim_sign_up(binding, now, "email") },
      ->(binding, now) { claim_sign_up(binding, now, "telephone") },
    )

    assert_equal ["email"], @binding.association(:sign_up_flows).scope.pluck(:entry_method)
    assert_not @binding.sign_in_flows.exists?
  end

  test "only one concurrently submitted Sign In method claims an admission" do
    admit("sign_in")
    race_method_claims(
      ->(binding, now) { claim_sign_in(binding, now, "email", "email_otp") },
      ->(binding, now) { claim_sign_in(binding, now, "passkey", "passkey_assertion") },
    )

    assert_equal ["email"], @binding.association(:sign_in_flows).scope.pluck(:entry_method)
    assert_not @binding.sign_up_flows.exists?
  end

  private

  def admit(intent)
    @binding, @ceremony, @parent = AuthAdmissionTestFactory.admit!(intent:)
  end

  def claim_sign_up(binding, now, method)
    binding.claim_contact_sign_up!(method:, now:, nonce_digest: "a" * 64, expires_at: binding.curfew_at)
  end

  def claim_sign_in(binding, now, method, phase)
    binding.claim_sign_in_method!(
      method:, phase:, now:, nonce_digest: "b" * 64, expires_at: binding.curfew_at, registration_reference: nil,
    )
  end

  def race_method_claims(first, second)
    ready = Queue.new
    worker = nil
    BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
      binding: @binding, ceremony_session_id: @ceremony.id,
    ) do |locked, _parent, _ceremony, now|
      worker =
        Thread.new do
          OpBaseAppRecord.connection_pool.with_connection do |connection|
            contender = ClientAuthAdmissionBinding.includes(:authorization_transaction).find(@binding.id)
            ready << connection.select_value("SELECT pg_backend_pid()").to_i
            BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
              binding: contender, ceremony_session_id: @ceremony.id,
            ) do |binding, _transaction, _session, decision_time|
              second.call(binding, decision_time)
            end
          end
        rescue ClientAuthAdmissionBinding::SignMethodAlreadyStarted => e
          e
        end
      pid = Timeout.timeout(5) { ready.pop }
      wait_for_database_lock(pid)
      first.call(locked, now)
    end

    assert_instance_of ClientAuthAdmissionBinding::SignMethodAlreadyStarted, Timeout.timeout(5) { worker.value }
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
end
