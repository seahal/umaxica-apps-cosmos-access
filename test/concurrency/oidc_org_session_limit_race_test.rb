# frozen_string_literal: true

require "test_helper"
require "timeout"

class OidcOrgSessionLimitRaceTest < ActiveSupport::TestCase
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
    @subject = SecureRandom.hex(8).upcase
    @transaction_ids = []
    @connection = new_store_connection
    @store = Valkey::AuthState::OpaqueAdmissionStore.new(connection: @connection)
    @authorizations = 2.times.map { create_authorized_org_result(subject: @subject) }
    @existing_root = create_existing_org_root(@subject)
  end

  teardown do
    @workers&.each { |worker| worker.join(10) }
    if @transaction_ids.any?
      bindings = OperatorAuthAdmissionBinding.where(authorization_transaction_id: @transaction_ids)
      session_ids = bindings.pluck(:auth_ceremony_session_id, :admitted_auth_ceremony_session_id).flatten.compact.uniq
      OperatorOidcAuthorizationCode.where(transaction_id: @transaction_ids).delete_all
      bindings.delete_all
      OperatorAuthCeremonyPasskeyEvidence.where(operator_auth_ceremony_session_id: session_ids).delete_all
      OperatorAuthCeremonySession.where(id: session_ids).delete_all
      OperatorOidcAuthorizationTransaction.where(id: @transaction_ids).destroy_all
    end
    if @existing_root
      OperatorToken.where(id: @existing_root.id).delete_all
      OperatorDeviceSession.where(id: @existing_root.device_session_id).delete_all
    end
    Umaxica::Valkey::Cleanup.delete_by_prefix(@connection, prefix: "#{@namespace}:") if @connection
    @connection&.close
  end

  test "concurrent Org completions at one existing session cannot both issue a second root" do
    ready = Queue.new
    outcomes = Queue.new
    @workers = []
    pool = OpBaseOrgRecord.connection_pool

    FeatureFlags.stub(:enabled?, false) do
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-browser-access-token") do
        pool.with_connection do |holder|
          holder.transaction do
            subjects = @authorizations.map { |transaction, _binding, _payload| transaction.reload.actor_ref }.uniq

            assert_equal 1, subjects.size
            assert_equal @subject, subjects.fetch(0)
            BaseSignInReservationWriter.new(realm: "org").lock_subject!(subjects.fetch(0))
            holder_pid = Integer(holder.select_value("SELECT pg_backend_pid()"))
            held_advisory_locks = Integer(
              holder.select_value(
                "SELECT count(*) FROM pg_locks WHERE pid = #{holder_pid} " \
                "AND locktype = 'advisory' AND granted",
              ),
            )

            assert_equal 1, held_advisory_locks
            @workers =
              @authorizations.map do |transaction, binding, payload|
                Thread.new do
                  pid =
                    OpBaseOrgRecord.connected_to(role: :writing) do
                      OpBaseOrgRecord.connection_pool.with_connection do |connection|
                        connection.execute("SET lock_timeout = '15s'")
                        Integer(connection.select_value("SELECT pg_backend_pid()"))
                      end
                    end
                  ready << pid
                  VisaAppOidcAuthorizationResultFinalizer.call!(
                    transaction:, binding:, result_payload: payload, current_root: nil,
                  )
                  outcomes << :issued
                rescue VisaAppOidcAuthorizationResultFinalizer::Refused => e
                  outcomes << [:refused, e.reason_code]
                rescue StandardError => e
                  outcomes << e
                ensure
                  ActiveRecord::Base.connection_handler.clear_active_connections!
                end
              end

            pids = Timeout.timeout(10) { @workers.size.times.map { ready.pop } }

            assert_equal @workers.size, pids.uniq.size
            begin
              Timeout.timeout(10) do
                loop do
                  unless @workers.all?(&:alive?)
                    completed =
                      begin
                        outcomes.pop(true)
                      rescue StandardError
                        nil
                      end
                    detail = completed.is_a?(StandardError) ? completed.full_message : completed.inspect

                    flunk("an Org completion returned before the subject lock was released (#{detail})")
                  end
                  holder.execute("SELECT pg_stat_clear_snapshot()")
                  blocked =
                    pids.all? do |pid|
                      blockers = holder.select_value("SELECT pg_blocking_pids(#{Integer(pid)})::text")
                      blockers&.include?(holder_pid.to_s)
                    end
                  break if blocked

                  sleep 0.01
                end
              end
            rescue Timeout::Error
              details =
                pids.map do |pid|
                  holder.select_one(
                    "SELECT wait_event_type, wait_event, state, pg_blocking_pids(pid)::text AS blockers, " \
                    "LEFT(query, 160) AS query " \
                    "FROM pg_stat_activity WHERE pid = #{Integer(pid)}",
                  )
                end

              message = "Org completions never waited on the subject lock " \
                        "(pids=#{pids.inspect}, holder=#{holder_pid}): #{details.inspect}"

              flunk(message)
            end

            assert_not_includes pids, holder_pid
          end
        end
      end
    end

    results = Timeout.timeout(20) { @workers.size.times.map { outcomes.pop } }
    errors = results.grep(StandardError)

    raise errors.first if errors.any?

    assert_equal 1, results.count(:issued)
    assert_equal [[:refused, "session_capacity_full"]], results.grep(Array)
    assert_equal OperatorToken::MAX_SESSIONS_PER_STAFF,
                 OperatorToken.active_status.where(subject_public_id: @subject, rotated_at: nil).count
  ensure
    @workers&.each { |worker| worker.join(10) }
  end

  private

  def create_authorized_org_result(subject:)
    transaction = create_org_authorization_transaction
    binding, admitted = create_org_admission(transaction, subject)
    payload = issue_and_consume_org_result(transaction, admitted, subject)

    [transaction, binding, payload]
  end

  def create_org_authorization_transaction
    client = OidcClientRegistry.find!("base-org-ww")
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "org", intent: "sign_in", params: {
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("operator").first,
        response_type: "code",
        scope: "openid",
        state: random_base64url(32),
        nonce: random_base64url(32),
        code_challenge: random_base64url(32),
        code_challenge_method: "S256",
      },
    ).transaction
    OperatorOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("operator"), realm: "org",
      dpop_jkt: "B" * 43, prompt: "omitted", max_age: -1, browser_digest: SecureRandom.random_bytes(32),
    )
    transaction
  end

  def create_org_admission(transaction, subject)
    auth_session, raw_sid = OperatorAuthCeremonySession.issue!
    browser_nonce = random_base64url(32)
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil, store: @store,
    )
    binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    binding.attach_auth_session!(auth_session:, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "org", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )
    admitted, = OperatorAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
      authorization_transaction_ref: transaction.transaction_id, expires_at: binding.curfew_at,
    )
    binding.redeem!(auth_session:, admitted_auth_session: admitted)
    admitted.record_passkey_evidence!(subject_ref: subject, authentication_epoch: 7)
    [binding, admitted]
  end

  def issue_and_consume_org_result(transaction, admitted, subject)
    method = BaseAppFapiAuthenticationProfile::OIDC_METHODS.fetch("passkey")
    issuance = BaseAuthAdmissionCoordinator.register_result_and_issue!(
      surface: "org", login_challenge: transaction.login_challenge,
      actor: Data.define(:public_id).new(subject), session_ref: admitted.sid_digest,
      auth_method: method, acr: BaseAppFapiAuthenticationProfile::ASSURANCE.fetch(method),
      authentication_event_at: admitted.authentication_event_at,
      ceremony_session_ref: admitted.sid_digest, store: @store,
    )
    admitted.complete!
    BaseAuthAdmissionCoordinator.consume_result_reference!(
      reference: issuance.reference, surface: "org", transaction_ref: transaction.transaction_id,
      expected_intent: transaction.intent, store: @store,
    )
  end

  def create_existing_org_root(subject)
    device = OperatorDeviceSession.create!(subject_public_id: subject)
    OperatorToken.create!(authentication_epoch: 0, subject_public_id: subject, device_session: device)
  end

  def new_store_connection
    @namespace = Umaxica::Valkey::Namespaces.admission(
      suite_run_id: "org-session-limit-#{SecureRandom.hex(8)}", worker_id: "w0", test_id: name,
    )
    Umaxica::Valkey::Connection.new(
      url: Umaxica::Valkey::Settings.current.auth_state.url, namespace: @namespace,
    )
  end

  def random_base64url(bytes)
    Base64.urlsafe_encode64(SecureRandom.random_bytes(bytes), padding: false)
  end
end
