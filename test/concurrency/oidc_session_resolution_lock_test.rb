# frozen_string_literal: true

require "test_helper"
require "timeout"

class OidcSessionResolutionLockTest < ActiveSupport::TestCase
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

  test "App resolution for one subject waits on the writer transaction across connections" do
    subject = PublicId.generate
    pool = ClientOidcSessionResolution.connection_pool
    ready = Queue.new
    contender = nil

    pool.with_connection do |holder|
      holder.transaction do
        ClientOidcSessionResolution.lock_subject!(subject)
        contender =
          Thread.new do
            pool.with_connection do |writer|
              writer.transaction do
                ready << writer.select_value("SELECT pg_backend_pid()")
                ClientOidcSessionResolution.lock_subject!(subject)
              end
            end
          end

        pid = Timeout.timeout(5) { ready.pop }

        assert_not_equal holder.select_value("SELECT pg_backend_pid()"), pid
        Timeout.timeout(5) do
          loop do
            waiting = holder.select_value("SELECT wait_event FROM pg_stat_activity WHERE pid = #{Integer(pid)}")
            break if waiting == "advisory"

            sleep 0.01
          end
        end

        assert_predicate contender, :alive?
      end
    end

    assert Timeout.timeout(5) { contender.join }
    contender.value
  ensure
    contender&.join(5)
  end
end
