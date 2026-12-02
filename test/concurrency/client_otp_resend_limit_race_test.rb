# frozen_string_literal: true

require "test_helper"

class ClientOtpResendLimitRaceTest < ActiveSupport::TestCase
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

  [
    [:email, ClientEmailCeremonyTransaction],
    [:telephone, ClientTelephoneCeremonyTransaction],
  ].each do |channel, model|
    test "#{channel} concurrent resend requests cannot exceed the shared limit" do
      attributes = {
        actor_ref: "resend-race-actor",
        session_ref: "resend-race-browser",
        operation: "sign_up",
        expires_at: model.database_now + 15.minutes,
      }
      attributes[(channel == :email) ? :email_candidate_ref : :telephone_candidate_ref] = "resend-race-candidate"
      transaction = model.create_transaction!(**attributes)
      (channel == :email) ? transaction.issue_email_otp!(purpose: "sign_up") :
        transaction.issue_telephone_otp!(purpose: "sign_up")
      transaction.update_columns(otp_issued_at: model.database_now - ContactOtpTimingValue::SEND_COOLDOWN - 1.second)
      2.times do
        decision_time = transaction.reload.otp_issued_at + ContactOtpTimingValue::SEND_COOLDOWN
        model.stub(:database_now, decision_time) { resend(channel, transaction) }
      end

      assert_equal 2, transaction.reload.otp_resend_count
      ready = Queue.new
      release = Queue.new
      outcomes = Queue.new
      ActiveRecord::Base.connection_handler.clear_active_connections!

      workers =
        2.times.map do
          Thread.new do
            model.connection_pool.with_connection do
              local = model.find(transaction.id)
              ready << true
              release.pop
              resend(channel, local)
              outcomes << :sent
            rescue resend_limit_error(channel)
              outcomes << :limited
            end
          rescue StandardError => e
            ready << e
            outcomes << e
          end
        end
      2.times { ready.pop }
      decision_time = transaction.reload.otp_issued_at + ContactOtpTimingValue::SEND_COOLDOWN
      clock = decision_time
      clock_lock = Mutex.new
      advancing_clock =
        lambda do
          clock_lock.synchronize do
            current_time = clock
            clock += ContactOtpTimingValue::SEND_COOLDOWN
            current_time
          end
        end
      model.stub(:database_now, advancing_clock) do
        2.times { release << true }
        workers.each(&:value)
        results = 2.times.map { outcomes.pop }

        assert_equal 1, results.count(:sent)
        assert_equal 1, results.count(:limited)
        assert_equal ContactOtpTimingValue::RESEND_LIMIT, transaction.reload.otp_resend_count
      end
    ensure
      workers&.each { |worker| worker.join(5) }
      transaction&.reload&.destroy!
    end
  end

  private

  def resend(channel, transaction)
    (channel == :email) ? transaction.reissue_email_otp! : transaction.reissue_telephone_otp!
  end

  def resend_limit_error(channel)
    (channel == :email) ? EmailCeremonyOtp::ResendLimitReached : TelephoneCeremonyOtp::ResendLimitReached
  end
end
