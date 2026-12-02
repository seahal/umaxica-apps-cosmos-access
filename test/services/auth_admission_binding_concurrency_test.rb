# frozen_string_literal: true

require "test_helper"
require "concurrent/executor/simple_executor_service"
require "timeout"

class AuthAdmissionBindingConcurrencyTest < ActiveSupport::TestCase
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

  %w(app org).each do |surface|
    test "#{surface} simultaneous exact Base confirmations converge on one immutable proof without admission" do
      issuance = OidcTestEntry.issue!(
        surface:, intent: "sign_in", base_browser_nonce: SecureRandom.hex(32), base_token: nil,
      )
      model = BaseAuthAdmissionCoordinator.admission_binding_model(surface)
      binding = model.find_by!(entry_ref: issuance.reference)
      continuity = model.auth_admission_session_class.issue!.first
      binding.attach_auth_session!(auth_session: continuity, confirmation_ref: SecureRandom.uuid)
      original_facts = binding.attributes.slice(
        "entry_ref", "confirmation_ref", "auth_ceremony_session_id", "base_browser_digest", "expires_at",
      )
      ready = Queue.new
      release = Queue.new
      ActiveRecord::Base.connection_handler.clear_active_connections!
      workers =
        Array.new(2) do
          Concurrent::Future.execute(executor: Concurrent::SimpleExecutorService.new) do
            model.connection_pool.with_connection(prevent_permanent_checkout: true) do |connection|
              ready << connection.select_value("SELECT pg_backend_pid()")
              release.pop
              candidate = model.find(binding.id)
              BaseAuthAdmissionCoordinator.with_admission_binding_lock!(candidate) do |locked|
                locked.confirm_base!(base_token: nil, browser_digest: original_facts.fetch("base_browser_digest"))
                locked.base_confirmed_at
              end
            end
          ensure
            # Release model-clock leases before the dedicated worker exits.
            ActiveRecord::Base.connection_handler.clear_active_connections!
          end
        end
      backends = Timeout.timeout(10) { Array.new(2) { ready.pop } }
      2.times { release << true }
      results = Timeout.timeout(10) { workers.map(&:value!) }

      assert_equal 2, backends.uniq.length
      assert_equal [binding.reload.base_confirmed_at], results.uniq
      assert_not_nil binding.base_confirmed_at
      assert_equal original_facts, binding.attributes.slice(*original_facts.keys)
      assert_nil binding.redeemed_at
      assert_nil binding.admitted_auth_ceremony_session_id
      assert_predicate continuity.reload, :active?
      assert_not_predicate continuity, :admitted?
      assert_equal "pending", issuance.transaction.reload.status_name
    ensure
      2.times { release << true } if release
      workers&.each { |worker| worker.wait(10) }
      binding&.delete
      issuance&.transaction&.delete
      continuity&.delete
    end

    test "#{surface} concurrent confirmed redemption rotates once and preserves the other tab's parent" do
      first = OidcTestEntry.issue!(
        surface:, intent: "sign_in", base_browser_nonce: "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn", base_token: nil,
      )
      sibling = OidcTestEntry.issue!(
        surface:, intent: "sign_in", base_browser_nonce: "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn", base_token: nil,
      )
      model = BaseAuthAdmissionCoordinator.admission_binding_model(surface)
      auth_model = model.auth_admission_session_class
      bindings = [first, sibling].map { |issued| model.find_by!(entry_ref: issued.reference) }
      original, raw_sid = auth_model.issue!
      bindings.each do |binding|
        binding.attach_auth_session!(auth_session: original, confirmation_ref: SecureRandom.uuid)
        binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
      end
      ready = Queue.new
      release = Queue.new
      ActiveRecord::Base.connection_handler.clear_active_connections!
      workers =
        Array.new(2) do
          Concurrent::Future.execute(executor: Concurrent::SimpleExecutorService.new) do
            model.connection_pool.with_connection(prevent_permanent_checkout: true) do |connection|
              ready << connection.select_value("SELECT pg_backend_pid()")
              release.pop
              BaseAuthAdmissionCoordinator.with_admission_binding_lock!(model.find(bindings.first.id)) do |locked|
                BaseAuthAdmissionCoordinator.consume_entry_reference!(
                  reference: first.reference, surface:, expected_intent: "sign_in",
                  binding: locked, raw_auth_sid: raw_sid,
                )
                admitted, = auth_model.rotate_and_admit!(
                  admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
                  authorization_transaction_ref: first.transaction.transaction_id,
                )
                locked.redeem!(auth_session: original, admitted_auth_session: admitted)
                [:redeemed, admitted.id]
              end
            rescue BaseAuthAdmissionCoordinator::Denied, AuthCeremonySession::InvalidTransition
              [:refused, nil]
            end
          ensure
            # Release model-clock leases before the dedicated worker exits.
            ActiveRecord::Base.connection_handler.clear_active_connections!
          end
        end
      backends = Timeout.timeout(10) { Array.new(2) { ready.pop } }
      2.times { release << true }
      results = Timeout.timeout(10) { workers.map(&:value!) }
      winner = results.find { |status, _identity| status == :redeemed }

      assert_equal 2, backends.uniq.length
      assert_equal %i(redeemed refused), results.map(&:first).sort
      assert_equal winner.last, bindings.first.reload.admitted_auth_ceremony_session_id
      assert_not_predicate original.reload, :active?
      assert_equal 1, auth_model.where(previous_sid_digest: original.sid_digest).count
      assert_nil bindings.last.reload.redeemed_at
      assert_equal "pending", sibling.transaction.reload.status_name
      assert_raises(BaseAuthAdmissionCoordinator::Denied) do
        BaseAuthAdmissionCoordinator.consume_entry_reference!(
          reference: sibling.reference, surface:, expected_intent: "sign_in", binding: bindings.last,
          raw_auth_sid: raw_sid,
        )
      end
    ensure
      2.times { release << true } if release
      workers&.each { |worker| worker.wait(10) }
      bindings&.each(&:delete)
      auth_model&.where(previous_sid_digest: original.sid_digest)&.delete_all if original
      original&.delete
      first&.transaction&.delete
      sibling&.transaction&.delete
    end

    test "#{surface} competing Auth attachment has one winner under real Ticket row locks" do
      issuance = OidcTestEntry.issue!(
        surface:, intent: "sign_in", base_browser_nonce: SecureRandom.hex(32), base_token: nil,
      )
      model = BaseAuthAdmissionCoordinator.admission_binding_model(surface)
      binding = model.find_by!(entry_ref: issuance.reference)
      auth_model = model.auth_admission_session_class
      sessions = Array.new(2) { auth_model.issue!.first }
      ready = Queue.new
      release = Queue.new
      ActiveRecord::Base.connection_handler.clear_active_connections!
      workers =
        sessions.map do |session_record|
          Concurrent::Future.execute(executor: Concurrent::SimpleExecutorService.new) do
            model.connection_pool.with_connection(prevent_permanent_checkout: true) do |connection|
              ready << connection.select_value("SELECT pg_backend_pid()")
              release.pop
              candidate = model.find(binding.id)
              BaseAuthAdmissionCoordinator.with_admission_binding_lock!(candidate) do |locked|
                locked.attach_auth_session!(
                  auth_session: auth_model.find(session_record.id), confirmation_ref: SecureRandom.uuid,
                )
              end
              [:attached, session_record.id]
            rescue AuthAdmissionBinding::InvalidTransition => e
              [:refused, e.class]
            end
          ensure
            # Release model-clock leases before the dedicated worker exits.
            ActiveRecord::Base.connection_handler.clear_active_connections!
          end
        end
      backends = Timeout.timeout(10) { Array.new(2) { ready.pop } }
      2.times { release << true }
      results = Timeout.timeout(10) { workers.map(&:value!) }
      winner = results.find { |status, _identity| status == :attached }

      assert_equal 2, backends.uniq.length
      assert_equal %i(attached refused), results.map(&:first).sort
      assert_equal winner.last, binding.reload.auth_ceremony_session_id
      assert_nil binding.base_confirmed_at
      assert_nil binding.redeemed_at
      assert sessions.all? { |record| record.reload.active? && !record.admitted? }
    ensure
      2.times { release << true } if release
      workers&.each { |worker| worker.wait(10) }
      binding&.delete
      issuance&.transaction&.delete
      sessions&.each(&:delete)
    end

    test "#{surface} waiting authentication commit rechecks curfew after acquiring parent and binding locks" do
      issuance = OidcTestEntry.issue!(
        surface:, intent: "sign_in", base_browser_nonce: SecureRandom.hex(32), base_token: nil,
      )
      model = BaseAuthAdmissionCoordinator.admission_binding_model(surface)
      auth_model = model.auth_admission_session_class
      binding = model.find_by!(entry_ref: issuance.reference)
      attached, raw_sid = auth_model.issue!(expires_at: binding.curfew_at)
      binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
      binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
      BaseAuthAdmissionCoordinator.consume_entry_reference!(
        reference: issuance.reference, surface:, expected_intent: "sign_in", binding:, raw_auth_sid: raw_sid,
      )
      admitted, = auth_model.rotate_and_admit!(
        admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
        authorization_transaction_ref: issuance.transaction.transaction_id, expires_at: binding.curfew_at,
      )
      binding.redeem!(auth_session: attached, admitted_auth_session: admitted)
      deadline = model.database_now + 2.seconds
      binding.update_column(:curfew_at, deadline)

      holder_ready = Queue.new
      waiter_started = Queue.new
      release_holder = Queue.new
      outcome = Queue.new
      holder =
        Thread.new do
          model.connection_pool.with_connection do
            BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
              binding: model.includes(:authorization_transaction).find(binding.id), ceremony_session_id: admitted.id,
            ) do
              holder_ready << true
              release_holder.pop
            end
          end
        ensure
          ActiveRecord::Base.connection_handler.clear_active_connections!
        end
      Timeout.timeout(10) { holder_ready.pop }
      waiter =
        Thread.new do
          model.connection_pool.with_connection do |connection|
            connection.transaction do
              connection.execute("SET LOCAL lock_timeout = '10s'")
              waiter_started << connection.select_value("SELECT pg_backend_pid()").to_i
              BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
                binding: model.includes(:authorization_transaction).find(binding.id), ceremony_session_id: admitted.id,
              ) do
                outcome << :committed
              end
            end
          rescue BaseAuthAdmissionCoordinator::Denied => e
            outcome << e
          ensure
            ActiveRecord::Base.connection_handler.clear_active_connections!
          end
        end

      waiter_pid = Timeout.timeout(10) { waiter_started.pop }
      Timeout.timeout(10) do
        loop do
          blocked =
            model.uncached do
              model.connection.select_value("SELECT cardinality(pg_blocking_pids(#{Integer(waiter_pid)})) > 0")
            end
          break if blocked

          Thread.pass
        end
      end
      remaining = deadline - model.database_now
      sleep(remaining + 0.1) if remaining.positive?
      release_holder << true
      holder.join(10)
      result = Timeout.timeout(10) { outcome.pop }
      waiter.join(10)

      assert_instance_of BaseAuthAdmissionCoordinator::Denied, result
      assert_equal "expired_admission", result.code
      assert_predicate binding.reload, :redeemed?
      assert_predicate admitted.reload, :admitted?
      assert_not_predicate admitted, :authentication_evidence_recorded?
      assert_equal "pending", issuance.transaction.reload.status_name
    ensure
      release_holder << true if release_holder
      holder&.join(10)
      waiter&.join(10)
      binding&.delete
      auth_model&.where(previous_sid_digest: attached&.sid_digest)&.delete_all if attached
      attached&.delete
      issuance&.transaction&.delete
    end
  end
end
