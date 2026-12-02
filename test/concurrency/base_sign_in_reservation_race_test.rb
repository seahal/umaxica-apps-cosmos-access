# frozen_string_literal: true

require "test_helper"
require "timeout"

class BaseSignInReservationRaceTest < ActiveSupport::TestCase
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

  test "the cancelled reservation defeats activation already waiting on the subject lock" do
    transaction = create_authorization
    subject = PublicId.generate
    writer = BaseSignInReservationWriter.new(realm: "app")
    reservation = OpBaseAppSignInReservation.create!(
      public_id: PublicId.generate, authorization_transaction_id: transaction.id,
      client_id: "base-app-ww", subject_ref: subject, browser_binding_digest: "race-fixture",
      sender_thumbprint: SecureRandom.urlsafe_base64(32), authentication_evidence_id: 1,
      deadline_at: transaction.login_challenge_expires_at, state: "pending",
    )
    options = { reference: reservation.public_id, revision: 0, sender_thumbprint: reservation.sender_thumbprint }
    options[:completion] = PublicId.generate
    worker =
      OpBaseAppRecord.connected_to(role: :writing) do
        cancel_while_activation_waits(writer, subject, options)
      end

    decision = Timeout.timeout(5) { worker.value }

    assert_equal(
      { reservation: reservation.public_id, completion: options.fetch(:completion), outcome: "cancelled" },
      decision,
    )
    assert_equal "cancelled", reservation.reload.state
    assert_not OpBaseAppSignInActivation.exists?(reservation_id: reservation.id)
    assert_not ClientToken.exists?(subject_public_id: subject)
  ensure
    worker&.join(5)
    reservation&.destroy!
    ClientOidcAuthorizationTransaction.where(id: transaction.id).delete_all if transaction
  end

  private

  def cancel_while_activation_waits(writer, subject, options)
    pool = OpBaseAppSignInReservation.connection_pool
    waiting = Queue.new
    contender = nil
    pool.with_connection do |holder|
      holder.transaction do
        writer.lock_subject!(subject)
        contender =
          Thread.new do
            OpBaseAppRecord.connected_to(role: :writing) do
              pool.with_connection do |connection|
                waiting << Integer(connection.select_value("SELECT pg_backend_pid()"))
                writer.activate!(**options)
              end
            end
          end
        wait_for_admission_lock(holder, waiting, contender)

        assert_equal "cancelled", writer.cancel!(**options.except(:completion)).fetch(:outcome)
      end
    end
    contender
  end

  def wait_for_admission_lock(observer, waiting, contender)
    Timeout.timeout(5) do
      pid = waiting.pop
      loop do
        flunk("activation returned without waiting on the subject lock") unless contender.alive?
        break if observer.execute("SELECT cardinality(pg_blocking_pids(#{pid}))").getvalue(0, 0).to_i.positive?

        sleep 0.01
      end
    end
  end

  def create_authorization
    client = OidcClientRegistry.find!("base-app-ww")
    OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent: "sign_in", params: {
        client_id: client.client_id,
        response_type: "code",
        scope: "openid",
        redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: SecureRandom.urlsafe_base64(32),
        code_challenge_method: "S256",
      },
    ).transaction
  end
end
