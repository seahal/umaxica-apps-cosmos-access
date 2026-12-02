# frozen_string_literal: true

require "test_helper"

class SignUpFlowAdmissionOwnershipTest < ActiveSupport::TestCase
  setup do
    @contexts = {}
    [
      [:app, "client", ClientSignUpFlow, ClientAuthAdmissionBinding, ClientAuthCeremonySession],
    ].each do |surface, realm, flow_class, binding_class, ceremony_class|
      @contexts[surface] =
        2.times.map do
          client_id = "core-#{surface}-jp"
          parent = OidcAuthorizationTransactionCoordinator.issue!(
            surface: surface, intent: "authentication",
            params: {
              client_id: client_id,
              redirect_uri: OidcClientRegistry.find!(client_id).redirect_uris_by_realm.fetch(realm).first,
              response_type: "code",
              scope: "openid profile",
              prompt: "create",
              state: SecureRandom.hex(16),
              nonce: SecureRandom.hex(16),
              code_challenge: "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
              code_challenge_method: "S256",
            },
          ).transaction
          issuance = BaseAuthAdmissionCoordinator.issue_handoff!(
            transaction: parent, base_browser_nonce: SecureRandom.hex(32), base_token: nil,
          )
          binding = binding_class.find_by!(entry_ref: issuance.reference)
          attached, raw_sid = ceremony_class.issue!
          binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
          binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
          ceremony, = ceremony_class.rotate_and_admit!(
            admission_purpose: "authentication_handoff", previous_raw_sid: raw_sid,
            authorization_transaction_ref: parent.transaction_id,
          )
          binding.redeem!(auth_session: attached, admitted_auth_session: ceremony)
          { parent: parent, binding: binding, ceremony: ceremony, flow_class: flow_class }
        end
    end
  end

  %i(app).each do |surface|
    test "#{surface} completed Flow preserves its historical principal and retention until collection" do
      own = @contexts.fetch(surface).first
      flow_class = own.fetch(:flow_class)
      historical_principal_id = 123_456
      now = flow_class.database_now
      flow = flow_class.create!(
        auth_admission_binding: own.fetch(:binding), principal_id: historical_principal_id,
        step: "completed", status_id: flow_class.status_id_for("COMPLETED"), completed_at: now,
        entry_method: "email", issued_at: now, expires_at: now + 15.minutes,
        nonce_digest: flow_class.digest_nonce("owner-browser"),
      )
      later = now + 3.hours

      assert_predicate flow, :cleanup_idle?
      assert_not AuthAdmissionBindingPurger.purge_for_parent!(
        parent: own.fetch(:parent), now: later, retention_period: 1.second,
      )
      assert flow_class.exists?(flow.id), "default infinite retention is not shortened"
      assert_equal historical_principal_id, flow.reload.principal_id
      flow.discard_now!(purge_after: 2.hours)
      boundary = flow.reload.purge_eligible_at

      assert_not AuthAdmissionBindingPurger.purge_for_parent!(
        parent: own.fetch(:parent), now: boundary - Rational(1, 1_000_000), retention_period: 1.second,
      )
      assert_equal historical_principal_id, flow.reload.principal_id

      assert AuthAdmissionBindingPurger.purge_for_parent!(
        parent: own.fetch(:parent), now: boundary, retention_period: 1.second,
      )
      assert_not flow_class.exists?(flow.id)
      assert_not own.fetch(:binding).class.exists?(own.fetch(:binding).id)
    end

    test "#{surface} creation refuses missing Admission and a parent at or beyond its deadline" do
      own = @contexts.fetch(surface).first
      binding = own.fetch(:binding)
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      attributes = {
        step: "start",
        entry_method: "email",
        issued_at: now,
        expires_at: now + 15.minutes,
        nonce_digest: flow_class.digest_nonce("owner-browser"),
      }
      missing = flow_class.new(attributes)

      assert_not missing.valid?
      assert missing.errors.of_kind?(:auth_admission_binding, :blank)
      [-Rational(1, 1_000_000), 0, Rational(1, 1_000_000)].each do |offset|
        binding.class.stub(:database_now, own.fetch(:parent).reload.expires_at + offset) do
          candidate = flow_class.new(attributes.merge(auth_admission_binding: binding))

          assert_equal offset.negative?, candidate.valid?, "parent expiry offset #{offset}"
          assert_equal !offset.negative?, candidate.errors.key?(:auth_admission_binding)
        end
      end
      own.fetch(:parent).prepare_cancellation_handoff!(
        reference: SecureRandom.uuid, ciphertext: "retained-cancellation-proof",
      )
      own.fetch(:parent).cancel!(cancellation_handoff_digest: SecureRandom.hex(32))
      cancelled = flow_class.new(attributes.merge(auth_admission_binding: binding))

      assert_not cancelled.valid?
      assert cancelled.errors.key?(:auth_admission_binding)
      assert_equal 0, flow_class.where(auth_admission_binding_id: binding.id).count
    end

    test "#{surface} refuses absent admission proof and malformed continuity before selecting a Flow" do
      own = @contexts.fetch(surface).first
      binding = own.fetch(:binding)
      ceremony = own.fetch(:ceremony)
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      flow = flow_class.create!(
        auth_admission_binding: binding, step: "start", entry_method: "email",
        issued_at: now, expires_at: now + 15.minutes, nonce_digest: flow_class.digest_nonce("owner-browser"),
      )
      session = {}
      locator = SignUpCycleLocator.new(session, surface: surface)
      before = flow.attributes
      assert_raises(SignUpCycleLocator::OwnershipMismatch) do
        locator.current(admission_binding: nil, ceremony_session: ceremony)
      end
      assert_raises(SignUpCycleLocator::OwnershipMismatch) do
        locator.current(admission_binding: binding, ceremony_session: nil)
      end
      ["", [], {}, { "public_id" => flow.public_id },
       { "public_id" => flow.public_id, "nonce" => "" },].each do |payload|
        session[SignUpCycleLocator::SESSION_KEYS.fetch(surface)] = payload
        assert_raises(SignUpCycleLocator::OwnershipMismatch) do
          locator.current(admission_binding: binding, ceremony_session: ceremony)
        end
        assert_equal before, flow.reload.attributes
      end
      foreign_class = OperatorSignUpFlow
      assert_raises(ArgumentError) { SignUpCycleLocator.new({}, surface: surface, cycle_class: foreign_class) }
    end

    test "#{surface} terminal Flow remains retained and releases its admission Binding at the boundary" do
      own = @contexts.fetch(surface).first
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      flow = flow_class.create!(
        auth_admission_binding: own.fetch(:binding), step: "start", entry_method: "email",
        issued_at: now, expires_at: now + 15.minutes, nonce_digest: flow_class.digest_nonce("owner-browser"),
      )
      parent = own.fetch(:parent)
      binding = own.fetch(:binding)
      locator = SignUpCycleLocator.new({}, surface: :app)
      retention = 1.second
      later = now + 3.hours

      assert locator.unreleased_attempt?(admission_binding: binding, ceremony_session: own.fetch(:ceremony))
      travel 16.minutes do
        assert locator.unreleased_attempt?(admission_binding: binding, ceremony_session: own.fetch(:ceremony))
      end
      assert_not AuthAdmissionBindingPurger.purge_for_parent!(parent: parent, now: later, retention_period: retention)
      assert flow_class.exists?(flow.id)
      assert binding.class.exists?(binding.id)

      terminal_at = flow_class.database_now
      flow_class.stub(:database_now, terminal_at) { flow.cancel_sign_up! }

      assert_predicate flow.reload, :sign_up_cancelled?
      assert_predicate flow, :cleanup_completed?
      assert_equal [flow.created_at, terminal_at].max, flow.discard_at
      assert_equal terminal_at + flow_class::TERMINAL_RETENTION_PERIOD, flow.purge_eligible_at
      assert_not locator.unreleased_attempt?(admission_binding: binding, ceremony_session: own.fetch(:ceremony))
      auth_sessions =
        binding.class.auth_admission_session_class.where(
          id: [binding.auth_ceremony_session_id, binding.admitted_auth_ceremony_session_id].compact,
        )
      retained_at = [parent.expires_at, binding.expires_at, binding.updated_at]
      retained_at.concat(
        auth_sessions.flat_map do |auth_session|
          [auth_session.expires_at, auth_session.completed_at, auth_session.cancelled_at, auth_session.revoked_at]
        end.compact,
      )
      boundary = [flow.purge_eligible_at, retained_at.max + retention].max

      assert_not AuthAdmissionBindingPurger.purge_for_parent!(
        parent: parent, now: boundary - Rational(1, 1_000_000), retention_period: retention,
      )
      assert AuthAdmissionBindingPurger.purge_for_parent!(parent: parent, now: boundary, retention_period: retention)
      assert_not flow_class.exists?(flow.id)
      assert_not binding.class.exists?(binding.id)
    end

    test "#{surface} terminal Flow with unfinished cleanup retains its Binding" do
      own = @contexts.fetch(surface).first
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      flow = flow_class.create!(
        auth_admission_binding: own.fetch(:binding), status_id: flow_class.status_id_for("CANCELLED"),
        step: "cancelled", cancelled_at: now, cleanup_status_id: ClientSignUpFlowCleanupStatus::IDLE,
        discard_at: now, purge_eligible_at: now + 1.minute, entry_method: "email",
        issued_at: now, expires_at: now + 15.minutes, nonce_digest: flow_class.digest_nonce("owner-browser"),
      )
      before = flow.reload.attributes

      assert_not AuthAdmissionBindingPurger.purge_for_parent!(
        parent: own.fetch(:parent), now: now + 3.hours, retention_period: 1.second,
      )
      assert_equal before, flow.reload.attributes
      assert own.fetch(:binding).class.exists?(own.fetch(:binding).id)
    end

    test "#{surface} HALTED transition closes local cleanup and schedules terminal retention" do
      own = @contexts.fetch(surface).last
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      flow = flow_class.create!(
        auth_admission_binding: own.fetch(:binding), step: "start", entry_method: "email",
        issued_at: now, expires_at: now + 15.minutes, nonce_digest: flow_class.digest_nonce("halted-browser"),
      )

      flow_class.stub(:database_now, now) { flow.halt_sign_up! }

      assert_predicate flow.reload, :sign_up_halted?
      assert_predicate flow, :cleanup_completed?
      assert_equal now, flow.cleanup_completed_at
      assert_equal [flow.created_at, now].max, flow.discard_at
      assert_equal now + flow_class::TERMINAL_RETENTION_PERIOD, flow.purge_eligible_at
    end

    test "#{surface} allows one in-progress Flow per Binding and preserves terminal history" do
      own, other = @contexts.fetch(surface)
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      attributes = {
        auth_admission_binding: own.fetch(:binding),
        step: "start",
        entry_method: "email",
        issued_at: now,
        expires_at: now + 15.minutes,
        nonce_digest: flow_class.digest_nonce("owner-browser"),
      }
      flow = flow_class.create!(attributes)

      assert_equal own.fetch(:binding).id, flow.auth_admission_binding_id
      raw_duplicate = flow.attributes.except("id").merge("public_id" => PublicId.generate)
      assert_raises(ActiveRecord::RecordNotUnique) do
        flow_class.transaction(requires_new: true) { flow_class.insert_all!([raw_duplicate]) }
      end
      duplicate = flow_class.new(attributes)

      assert_not duplicate.valid?
      assert duplicate.errors.of_kind?(:auth_admission_binding_id, :taken)
      assert_raises(ActiveRecord::RecordInvalid) do
        flow_class.transaction(requires_new: true) { flow_class.create!(attributes) }
      end
      assert_raises(ActiveRecord::ReadonlyAttributeError) do
        flow.update!(auth_admission_binding_id: other.fetch(:binding).id)
      end
      assert_equal own.fetch(:binding).id, flow.reload.auth_admission_binding_id

      flow.cancel_sign_up!
      replacement = flow_class.create!(attributes)

      assert_not_equal flow.id, replacement.id
      assert_predicate flow.reload, :sign_up_cancelled?
      assert_equal 2, flow_class.where(auth_admission_binding_id: own.fetch(:binding).id).count
      assert_raises(ActiveRecord::DeleteRestrictionError) { own.fetch(:binding).destroy! }
      error =
        assert_raises(ActiveRecord::StatementInvalid) do
          own.fetch(:binding).class.transaction(requires_new: true) do
            own.fetch(:binding).class.where(id: own.fetch(:binding).id).delete_all
          end
        end

      assert_kind_of PG::RestrictViolation, error.cause
    end

    test "#{surface} refuses a missing or nonexistent owner at the database boundary" do
      own = @contexts.fetch(surface).first
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      valid = flow_class.create!(
        auth_admission_binding: own.fetch(:binding), step: "start", entry_method: "email",
        issued_at: now, expires_at: now + 15.minutes, nonce_digest: flow_class.digest_nonce("owner-browser"),
      )
      attributes = valid.attributes.except("id").merge("public_id" => PublicId.generate)

      assert_raises(ActiveRecord::NotNullViolation) do
        flow_class.transaction(requires_new: true) do
          flow_class.insert_all!([attributes.except("auth_admission_binding_id")])
        end
      end
      assert_raises(ActiveRecord::InvalidForeignKey) do
        flow_class.transaction(requires_new: true) do
          flow_class.insert_all!([attributes.merge("auth_admission_binding_id" => -1)])
        end
      end
    end

    test "#{surface} locator rejects another Binding's hint and resolves only its admitted owner" do
      own, other = @contexts.fetch(surface)
      flow_class = own.fetch(:flow_class)
      now = flow_class.database_now
      flows =
        [own, other].map do |context|
          flow_class.create!(
            auth_admission_binding: context.fetch(:binding), step: "start", entry_method: "email",
            issued_at: now, expires_at: now + 15.minutes, nonce_digest: flow_class.digest_nonce("owner-browser"),
          )
        end
      session = {}
      locator = SignUpCycleLocator.new(session, surface: surface)
      locator.issue!(flows.fetch(1), nonce: "foreign-browser")
      before = flows.map(&:attributes)

      assert_raises(SignUpCycleLocator::OwnershipMismatch) do
        locator.current(admission_binding: own.fetch(:binding), ceremony_session: own.fetch(:ceremony))
      end
      assert_equal before, flows.map { |flow| flow.reload.attributes }
      locator.clear!

      assert_equal flows.fetch(0), locator.current(
        admission_binding: own.fetch(:binding), ceremony_session: own.fetch(:ceremony),
      )
      assert_raises(SignUpCycleLocator::OwnershipMismatch) do
        locator.current(
          admission_binding: own.fetch(:binding), ceremony_session: other.fetch(:ceremony),
        )
      end
      assert_raises(SignUpCycleLocator::OwnershipMismatch) do
        locator.current(
          admission_binding: own.fetch(:binding), ceremony_session: own.fetch(:ceremony),
          public_id: flows.fetch(1).public_id,
        )
      end
    end
  end
end
