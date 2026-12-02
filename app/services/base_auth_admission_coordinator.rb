# typed: false
# frozen_string_literal: true

# Base issues and Auth/Base consume purpose-specific opaque admission/result
# codes. Raw codes never persist; Valkey OpaqueAdmissionStore keys by digest.
require "digest"

class BaseAuthAdmissionCoordinator < ApplicationService
  CLIENT_BINDING_PROOF_PARAMS = %w(
    auth_sid sid auth_ceremony_session_id admitted_auth_ceremony_session_id base_token_id
    base_browser_digest confirmation_ref sign_in_flow_id authorization_transaction_id
    step_up_ceremony_transaction_id parent_kind purpose browser_nonce
  ).freeze

  # `code` is the internal refusal taxonomy for logs; responses stay generic.
  class Denied < StandardError
    attr_reader :code, :context

    public

    def initialize(message = nil, code: "unclassified", context: {})
      unless IdentityStepUpCeremonyContract::REFUSAL_CODES.include?(code)
        raise ArgumentError, "unknown refusal code: #{code.inspect}"
      end

      super(message)
      @code = code
      @context = context.to_h.stringify_keys.freeze
    end
  end

  TICKET_CEREMONY_PURPOSES = %w(step_up reauthentication bootstrap credential_registration credential_change).freeze

  SURFACE_ACTOR = {
    "app" => "client",
    "org" => "operator",
  }.freeze

  HANDOFF_PURPOSE = {
    "authentication" => "authentication_handoff",
    "sign_in" => "authentication_handoff",
    "sign_up" => "authentication_handoff",
    "invitation" => "invitation_handoff",
    "step_up" => "step_up_handoff",
    "reauthentication" => "reauthentication_handoff",
    "bootstrap" => "bootstrap_handoff",
    "credential_registration" => "credential_registration_handoff",
    "credential_change" => "credential_change_handoff",
  }.freeze

  RESULT_PURPOSE = {
    "authentication" => "authentication_result",
    "sign_in" => "authentication_result",
    "sign_up" => "authentication_result",
    "invitation" => "invitation_result",
    "step_up" => "step_up_result",
    "reauthentication" => "reauthentication_result",
    "bootstrap" => "bootstrap_result",
    "credential_registration" => "credential_registration_result",
    "credential_change" => "credential_change_result",
  }.freeze

  CANCELLATION_PURPOSE = "cancellation_handoff"
  SWITCH_HANDOFF_VERSION = 2
  CONTINUATION_TTL = 10.seconds
  SWITCH_HANDOFF_TTL = CONTINUATION_TTL
  SWITCH_TARGETS = %w(sign_in sign_up).freeze
  CANCELLATION_HANDOFF_VERSION = 1

  CEREMONY_SESSION = {
    "app" => ClientAuthCeremonySession,
    "org" => OperatorAuthCeremonySession,
  }.freeze

  STEP_UP_TRANSACTION = {
    "app" => ClientStepUpCeremonyTransaction,
    "org" => OperatorStepUpCeremonyTransaction,
  }.freeze

  ADMISSION_BINDING = {
    "app" => ClientAuthAdmissionBinding,
    "org" => OperatorAuthAdmissionBinding,
  }.freeze

  Issuance = Data.define(:transaction, :code, :reference)
  TerminalOutcome = Data.define(:transaction)
  CancellationIssuance = Data.define(:transaction, :reference, :handoff)
  CancellationPreparation = Data.define(
    :transaction_ref, :surface, :reference, :handoff,
  )

  class << self
    public

    def issue_handoff!(transaction:, base_browser_nonce: nil, base_browser_digest: nil, base_token:, restart_of: nil,
                       store: default_store, entry_intent: nil)
      validate_browser_proof!(base_browser_nonce:, base_browser_digest:)
      purpose = handoff_purpose_for(transaction.intent)
      binding, code = issue_binding_and_transport!(
        transaction: transaction, purpose: purpose, base_browser_nonce: base_browser_nonce,
        base_browser_digest: base_browser_digest,
        base_token: base_token, restart_of:, store: store, entry_intent:,
      )
      Issuance.new(transaction: transaction, code: code, reference: binding.entry_ref)
    end

    # D06 Switch: a fresh admission for a parent whose earlier admissions were all redeemed by
    # ceremonies that have since been cancelled. Any redeemed admission whose ceremony is still
    # live keeps the ordinary refusal, so a Switch can never run beside an active ceremony.
    def issue_switch_admission!(transaction:, source_auth_session:, base_browser_nonce:, base_token:, target:,
                                entry_ref: nil, store: default_store)
      raise Denied.new("switch target is invalid", code: "invalid_admission") unless SWITCH_TARGETS.include?(target)
      unless source_auth_session.is_a?(ceremony_session_class(transaction.surface)) &&
          source_auth_session.cancelled_before_authentication_progress?
        raise Denied.new("switch ceremony is unavailable", code: "invalid_admission")
      end

      purpose = handoff_purpose_for(transaction.intent)
      binding, code = issue_binding_and_transport!(
        transaction: transaction, purpose: purpose, base_browser_nonce: base_browser_nonce,
        base_token: base_token, restart_of: nil, store: store, after_ended_ceremonies: true,
        entry_intent: target, switch_source_auth_session: source_auth_session, entry_ref:,
      )
      Issuance.new(transaction: transaction, code: code, reference: binding.entry_ref)
    end

    def validate_result_browser_binding!(transaction:, surface:, base_browser_nonce:, base_token:, cancellation: false,
                                         source_auth_session_id: nil, allow_switched: false)
      validate_result_browser_marker!(transaction, surface, base_browser_nonce)

      binding_model = admission_binding_model(surface)
      binding_model.connection_owner.connected_to(role: :writing) do
        binding_model.transaction do
          locked_transaction = transaction.class.lock.find(transaction.id)
          candidates = result_binding_candidates(
            binding_model, locked_transaction, allow_switched, source_auth_session_id,
          )
          rejection = { reason: "no_redeemed_binding" }
          binding = find_result_binding(
            candidates, locked_transaction, surface, base_browser_nonce, base_token, source_auth_session_id,
            rejection,
          )
          unless binding
            refuse_result_binding!(surface, rejection.fetch(:reason))
          end

          validate_result_binding_status!(binding, surface, allow_switched)
          validate_result_binding_curfew!(binding, surface, cancellation)

          binding
        end
      end
    rescue ActiveRecord::RecordNotFound
      raise Denied.new("result browser binding is unavailable", code: "return_binding_mismatch")
    end

    private

    def validate_result_browser_marker!(transaction, surface, base_browser_nonce)
      return if transaction.surface == surface.to_s && base_browser_nonce.is_a?(String) && base_browser_nonce.present?

      log_result_binding_rejection(surface, "browser_marker_missing_or_wrong_surface")
      raise Denied.new("result browser binding is missing", code: "return_binding_mismatch")
    end

    def result_binding_candidates(binding_model, transaction, allow_switched, source_auth_session_id)
      candidates = redeemed_bindings_for(binding_model, transaction)
      return candidates unless allow_switched && source_auth_session_id

      candidates.unscope(where: :status_id)
        .where(status_id: [AuthAdmissionBinding::REDEEMED_STATUS_ID, AuthAdmissionBinding::SWITCHED_STATUS_ID])
    end

    def find_result_binding(candidates, transaction, surface, nonce, base_token, source_auth_session_id, rejection)
      candidates.lock.to_a.find do |candidate|
        result_binding_candidate_matches?(
          candidate, transaction, surface, nonce, base_token, source_auth_session_id, rejection,
        )
      end
    end

    def result_binding_candidate_matches?(candidate, transaction, surface, nonce, base_token, source_auth_session_id,
                                          rejection)
      if source_auth_session_id && candidate.admitted_auth_ceremony_session_id != source_auth_session_id
        rejection[:reason] = "source_session_mismatch" if rejection.fetch(:reason) == "no_redeemed_binding"
        return false
      end

      expected = AuthAdmissionBinding.browser_digest(surface:, entry_ref: candidate.entry_ref, nonce:)
      unless ActiveSupport::SecurityUtils.secure_compare(candidate.base_browser_digest, expected)
        rejection[:reason] = "browser_marker_mismatch" unless rejection.fetch(:reason).start_with?("root_session_")
        return false
      end

      matches_root = result_root_context_matches?(candidate, transaction, base_token)
      rejection[:reason] = base_token ? "root_session_mismatch" : "root_session_missing" unless matches_root
      matches_root
    end

    def refuse_result_binding!(surface, reason)
      log_result_binding_rejection(surface, reason)
      raise Denied.new(
        "result browser binding is unavailable", code: "return_binding_mismatch", context: { reason: },
      )
    end

    def validate_result_binding_status!(binding, surface, allow_switched)
      return if binding.redeemed? || (allow_switched && binding.switched?)

      log_result_binding_rejection(surface, "binding_status_mismatch")
      raise Denied.new("result browser binding mismatch", code: "return_binding_mismatch")
    end

    def validate_result_binding_curfew!(binding, surface, cancellation)
      # The parent is locked before the OP clock is read, so concurrent finalization cannot move
      # this admission past its decision deadline.
      return if cancellation || binding.purpose != "authentication_handoff" ||
        AdmissionCurfewValue.for(binding).within?

      log_result_binding_rejection(surface, "admission_expired")
      raise Denied.new("sign-in path curfew has passed", code: "expired_admission")
    end

    def log_result_binding_rejection(surface, reason)
      Rails.logger.info(
        JitLogEvent.format("visa.oidc.browser_binding.rejected", surface: surface.to_s, reason:),
      )
    end

    public

    def validate_registration_restart_browser!(binding:, surface:, base_browser_nonce:, base_token:, scope:, method:)
      unless binding.is_a?(admission_binding_model(surface)) && !binding.retired? &&
          binding.parent_kind == :step_up_ceremony_transaction && binding.purpose == "credential_registration_handoff"
        raise Denied.new("registration restart is unavailable", code: "invalid_admission")
      end

      transaction = admission_parent_record(binding)
      unless transaction.purpose == "credential_registration" && transaction.required_scope == scope &&
          transaction.allowed_methods_array == [method.to_s]
        raise Denied.new("registration restart intent mismatch", code: "invalid_admission")
      end

      ensure_binding_browser_matches!(binding, surface:, nonce: base_browser_nonce)
      ensure_binding_token_matches!(binding, base_token)
      validate_admission_parent!(binding)
      validate_admission_root!(binding)
      binding
    end

    def validate_admission_continuation!(binding:, surface:, expected_intent:, allow_redeemed: false)
      unless binding.is_a?(admission_binding_model(surface))
        raise Denied.new("admission continuation is unavailable", code: "invalid_admission")
      end

      available = binding.live? || (allow_redeemed && binding.redeemed? && !binding.expired?)
      unless available && admission_reference_purposes(expected_intent).include?(binding.purpose)
        raise Denied.new("admission continuation is unavailable", code: "invalid_admission")
      end

      # The parent and root are authoritative for this decision, so read them through the primary.
      admission_binding_model(surface).connection_owner.connected_to(role: :writing) do
        validate_sign_in_path_curfew!(binding)
        validate_admission_parent!(binding)
        validate_admission_root!(binding)
        validate_entry_parent_intent!(binding, expected_intent)
      end
      binding
    end

    def consume_entry_reference!(reference:, surface:, expected_intent:, binding:, raw_auth_sid:, store: default_store)
      allowed_purposes = admission_reference_purposes(expected_intent)
      proof = validate_entry_binding!(
        reference: reference, surface: surface, allowed_purposes: allowed_purposes,
        binding: binding, raw_auth_sid: raw_auth_sid,
      )
      validate_entry_parent_intent!(binding, expected_intent)
      token = admission_base_token_record(binding)

      with_admission_ticket_locks!(binding, token, app_account_proof: proof) do |locked_binding, _parent|
        unless locked_binding.entry_ref == reference && locked_binding.live? &&
            locked_binding.confirmed? && locked_binding.attached? && allowed_purposes.include?(locked_binding.purpose)
          raise Denied.new("entry admission is unavailable", code: "invalid_admission")
        end

        now = locked_binding.class.database_now
        if locked_binding.purpose == "authentication_handoff" && locked_binding.curfew_at <= now
          raise Denied.new("sign-in path curfew has passed", code: "expired_admission")
        end

        validate_entry_parent_intent!(locked_binding, expected_intent)

        result = store.consume_reference!(
          reference: reference,
          purposes: allowed_purposes,
          expected: binding_expectations(
            surface: surface, subject_ref: binding_parent_reference(locked_binding),
          ),
        )
        raise Denied.new("entry admission missing", code: "invalid_admission") if result.missing?
        raise Denied.new("entry admission replay", code: "admission_replay") if result.replay?
        raise Denied.new("entry admission binding mismatch", code: "invalid_admission") if result.binding_mismatch?
        raise Denied.new("entry admission rejected", code: "invalid_admission") unless result.success?

        payload = result.payload
        validate_payload!(payload, surface: surface)
        validate_entry_payload_binding!(
          payload:, binding: locked_binding, expected_intent:,
        )
        payload
      end
    end

    def issue_result!(transaction:, ceremony_session_ref: nil, store: default_store)
      purpose = result_purpose_for(transaction.intent)
      reference = SecureRandom.uuid
      raw_code = SecureRandom.urlsafe_base64(Valkey::AuthState::OpaqueAdmissionStore::CODE_BYTES)
      result_digest = Valkey::AuthState::OpaqueAdmissionStore.digest_for(
        purpose: purpose,
        raw_code: raw_code,
      )
      locked_transaction, generation, result_ttl = prepare_result_delivery_with_curfew(
        transaction:, result_digest:, purpose:,
      )
      code = store.issue!(
        purpose: purpose,
        actor_type: SURFACE_ACTOR.fetch(transaction.surface),
        surface: transaction.surface,
        subject_ref: transaction.transaction_id,
        reference: reference,
        ceremony_session_ref: ceremony_session_ref,
        result_generation: generation,
        result_digest: result_digest,
        raw_code: raw_code,
        ttl: result_ttl,
      )
      Issuance.new(transaction: locked_transaction, code: code, reference: reference)
    end

    def issue_cancellation!(transaction:, ceremony_session_ref: nil, store: default_store)
      preparation = prepare_cancellation!(transaction:, ceremony_session_ref:, store:)
      commit_cancellation!(transaction:, preparation:)
    end

    # Performs the Valkey call before the caller acquires an actor or OP row lock.
    # The encrypted handoff remains unavailable until commit_cancellation! binds it to the OP row.
    def prepare_cancellation!(transaction:, ceremony_session_ref: nil, store: default_store)
      transaction =
        transaction.class.connection_owner.connected_to(role: :writing) do
          transaction.class.find(transaction.id)
        end
      now = transaction.class.database_now
      unless transaction.cancellation_handoff_available?(now: now)
        raise Denied.new("cancellation is unavailable", code: "transaction_unavailable")
      end

      curfew_at = authentication_handoff_curfew_at(transaction)
      remaining_bounds = [transaction.expires_at - now, CONTINUATION_TTL]
      remaining_bounds << (curfew_at - now) if curfew_at && curfew_at > now
      remaining = remaining_bounds.min
      remaining = 1.second if remaining <= 0
      handoff_expires_at = transaction.expires_at
      handoff_expires_at = curfew_at if curfew_at && curfew_at > now && curfew_at < handoff_expires_at

      reference, handoff =
        if transaction.cancellation_handoff_ref.present? || transaction.cancellation_handoff_ciphertext.present?
          reuse_cancellation_handoff!(
            transaction:, store:, ceremony_session_ref:, ttl: remaining, now:,
          )
        else
          raw_code = SecureRandom.urlsafe_base64(Valkey::AuthState::OpaqueAdmissionStore::CODE_BYTES)
          reference = SecureRandom.uuid
          handoff = encrypt_cancellation_handoff(
            surface: transaction.surface, transaction_ref: transaction.transaction_id,
            reference: reference, raw_code: raw_code, expires_at: handoff_expires_at,
          )
          store.issue!(
            purpose: CANCELLATION_PURPOSE,
            actor_type: SURFACE_ACTOR.fetch(transaction.surface), surface: transaction.surface,
            subject_ref: transaction.transaction_id, ceremony_session_ref: ceremony_session_ref,
            reference: reference, raw_code: raw_code, ttl: remaining, now:,
          )
          return CancellationPreparation.new(
            transaction_ref: transaction.transaction_id, surface: transaction.surface,
            reference:, handoff:,
          )
        end

      CancellationPreparation.new(
        transaction_ref: transaction.transaction_id, surface: transaction.surface,
        reference:, handoff:,
      )
    end

    # Binds and commits a prepared cancellation without external I/O. Callers that also
    # mutate OP-owned state keep both records in the same owning transaction.
    def commit_cancellation!(transaction:, preparation:)
      validate_cancellation_preparation!(transaction:, preparation:)

      transaction =
        transaction.class.connection_owner.connected_to(role: :writing) do
          transaction.class.connection_owner.transaction do
            transaction.with_lock do
              commit_prepared_cancellation!(transaction:, preparation:)
            end
          end
        end

      CancellationIssuance.new(
        transaction: transaction, reference: preparation.reference, handoff: preparation.handoff,
      )
    rescue ActiveRecord::RecordNotUnique
      raise Denied.new("cancellation handoff is already bound", code: "transaction_conflict")
    end

    def commit_authorization_cancellation!(transaction, handoff)
      return transaction unless transaction.is_a?(ClientOidcAuthorizationTransaction) ||
        transaction.is_a?(OperatorOidcAuthorizationTransaction)

      transaction.cancel!(cancellation_handoff_digest: cancellation_handoff_digest(handoff))
    end
    private :commit_authorization_cancellation!

    def read_cancellation_handoff!(handoff:, surface:, transaction_ref:, store: default_store)
      transaction, payload = validate_cancellation_handoff!(handoff:, surface:, transaction_ref:)
      consume_cancellation_handoff!(transaction:, payload:, handoff:, surface:, transaction_ref:, store:)
    end

    # D09 parent-authorization Cancel. The handoff is the same encrypted, single-use shape as the
    # Step-Up cancellation; it is accepted only when it equals the ciphertext stored on the loaded
    # authorization transaction, so a Step-Up handoff can never cancel a parent or the reverse.
    def read_authorization_cancellation_handoff!(handoff:, surface:, transaction_ref:, store: default_store)
      transaction, payload = validate_authorization_cancellation_handoff!(handoff:, surface:, transaction_ref:)
      consume_cancellation_handoff!(transaction:, payload:, handoff:, surface:, transaction_ref:, store:)
    end

    # D06 Switch. Auth authorizes a short-lived handoff. Visa switches the child under the parent lock.
    def switch_ceremony_progressed?(binding, ceremony)
      ceremony.authentication_evidence_recorded? ||
        binding.sign_method_started? ||
        ClientEmailCeremonyTransaction.exists?(
          surface: "app", operation: %w(sign_in sign_up), actor_ref: ceremony.authorization_transaction_ref,
          session_ref: ceremony.sid_digest,
        ) ||
        ClientTelephoneCeremonyTransaction.exists?(
          surface: "app", operation: "sign_up", actor_ref: ceremony.authorization_transaction_ref,
          session_ref: ceremony.sid_digest,
        ) ||
        IdentitySocialCeremonyCandidate.exists?(
          surface: "app", operation: "signup", transaction_id: ceremony.authorization_transaction_ref,
          actor_ref: ceremony.sid_digest, session_ref: ceremony.sid_digest,
        )
    end

    def switch_successor_transport_available?(entry_ref)
      default_store.read_reference!(reference: entry_ref, purposes: ["authentication_handoff"]).present?
    end

    def validate_switch_request!(transaction:, target:)
      validate_switch_target!(transaction:, target:)
    end

    def issue_switch_handoff!(transaction:, ceremony_session:, target:)
      validate_switch_target!(transaction:, target:)
      unless ceremony_session.admitted? &&
          ceremony_session.authorization_transaction_ref == transaction.transaction_id
        raise Denied.new("switch ceremony is not admitted for this parent", code: "invalid_admission")
      end

      now = transaction.class.database_now
      curfew_at = authentication_handoff_curfew_at(transaction)
      unless curfew_at && now < curfew_at
        raise Denied.new("switch admission curfew has passed or is missing", code: "expired_admission")
      end

      expires_at = now + SWITCH_HANDOFF_TTL
      expires_at = curfew_at if curfew_at < expires_at

      switch_handoff_encryptor.encrypt_and_sign(
        JSON.generate(
          "version" => SWITCH_HANDOFF_VERSION, "surface" => transaction.surface,
          "transaction_ref" => transaction.transaction_id, "ceremony_session_id" => ceremony_session.id,
          "target" => target, "expires_at" => expires_at.iso8601(6), "entry_ref" => SecureRandom.uuid,
        ),
      )
    end

    def read_switch_handoff!(handoff:, surface:)
      raise Denied.new("switch handoff is invalid", code: "invalid_admission") unless handoff.is_a?(String) &&
        handoff.present?

      payload = JSON.parse(switch_handoff_encryptor.decrypt_and_verify(handoff))
      unless payload.is_a?(Hash) && payload.fetch("version") == SWITCH_HANDOFF_VERSION &&
          payload.fetch("surface") == surface.to_s
        raise Denied.new("switch handoff is invalid", code: "invalid_admission")
      end

      transaction = authorization_transaction_for_exit(surface:, transaction_ref: payload.fetch("transaction_ref"))
      expires_at = Time.zone.iso8601(payload.fetch("expires_at"))
      unless expires_at > transaction.class.database_now
        raise Denied.new("switch handoff is invalid", code: "invalid_admission")
      end

      target = payload.fetch("target")
      validate_switch_target!(transaction:, target:)
      ceremony =
        ceremony_session_class(surface).connection_owner.connected_to(role: :writing) do
          ceremony_session_class(surface).find(payload.fetch("ceremony_session_id"))
        end
      unless ceremony.authorization_transaction_ref == transaction.transaction_id
        raise Denied.new("switch ceremony is not admitted for this parent", code: "invalid_admission")
      end

      entry_ref = payload.fetch("entry_ref")
      validate_admission_reference!(entry_ref, label: "switch successor")
      [transaction, target, ceremony, entry_ref, expires_at]
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature,
           JSON::ParserError, KeyError, TypeError, ArgumentError, ActiveRecord::RecordNotFound
      raise Denied.new("switch handoff is invalid", code: "invalid_admission")
    end

    def validate_authorization_cancellation_handoff!(handoff:, surface:, transaction_ref:)
      payload = decrypt_bound_cancellation_payload!(handoff:, surface:, transaction_ref:)
      transaction = authorization_transaction_for_exit(surface:, transaction_ref:)
      verify_stored_cancellation_handoff!(transaction:, reference: payload.fetch("reference"), handoff:)
      [transaction, payload]
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature,
           JSON::ParserError, KeyError, TypeError, ArgumentError
      raise Denied.new("cancellation handoff is invalid", code: "invalid_admission")
    end

    def consume_cancellation_handoff!(transaction:, payload:, handoff:, surface:, transaction_ref:, store:)
      reference = payload.fetch("reference")

      # A canceled transaction is the durable replay barrier. Once its handoff has been
      # accepted, the short-lived Valkey pointer may have expired; the encrypted handoff still
      # converges on the same idempotent cancellation without requiring a fresh code.
      if transaction.canceled?
        unless transaction.cancellation_handoff_digest == cancellation_handoff_digest(handoff)
          raise Denied.new("cancellation handoff digest mismatch", code: "return_binding_mismatch")
        end

        return transaction
      end

      result = store.consume_reference!(
        reference: reference, purposes: [CANCELLATION_PURPOSE],
        expected: { "surface" => surface.to_s, "subject_ref" => transaction_ref.to_s },
        tombstone_ttl: [transaction.expires_at - transaction.class.database_now, 1.second].max,
      )
      unless result.success? || result.replay? || result.missing?
        raise Denied.new("cancellation handoff is unavailable", code: "invalid_admission")
      end

      transaction
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature,
           JSON::ParserError, KeyError, TypeError
      raise Denied.new("cancellation handoff is invalid", code: "invalid_admission")
    end

    def validate_cancellation_handoff!(handoff:, surface:, transaction_ref:)
      payload = decrypt_bound_cancellation_payload!(handoff:, surface:, transaction_ref:)
      transaction = step_up_transaction_for(surface:, transaction_ref:)
      verify_stored_cancellation_handoff!(transaction:, reference: payload.fetch("reference"), handoff:)
      [transaction, payload]
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature,
           JSON::ParserError, KeyError, TypeError, ArgumentError
      raise Denied.new("cancellation handoff is invalid", code: "invalid_admission")
    end

    def encrypt_cancellation_handoff(surface:, transaction_ref:, reference:, raw_code:, expires_at:)
      encryptor = cancellation_handoff_encryptor
      encryptor.encrypt_and_sign(
        JSON.generate(
          "version" => CANCELLATION_HANDOFF_VERSION, "surface" => surface.to_s,
          "transaction_ref" => transaction_ref.to_s, "reference" => reference.to_s,
          "raw_code" => raw_code, "expires_at" => expires_at.iso8601,
        ),
      )
    end

    def cancellation_handoff_digest(handoff)
      raise ArgumentError, "cancellation handoff is blank" unless handoff.is_a?(String) && handoff.present?

      Digest::SHA256.hexdigest("cancellation-handoff:#{handoff}")
    end

    def resolve_step_up_admission!(payload:, surface:, expected_intent:)
      unless TICKET_CEREMONY_PURPOSES.include?(expected_intent.to_s)
        raise Denied.new("unsupported ceremony purpose", code: "malformed_request")
      end

      validate_payload!(payload, surface: surface)
      unless payload.fetch("purpose") == handoff_purpose_for(expected_intent)
        raise Denied.new("admission purpose mismatch", code: "invalid_admission")
      end

      model = STEP_UP_TRANSACTION.fetch(surface.to_s)
      model.connection_owner.connected_to(role: :writing) do
        transaction = model.find_by!(transaction_id: payload.fetch("subject_ref"), surface: surface.to_s)
        unless transaction.purpose == expected_intent.to_s && %w(pending verified).include?(transaction.status) &&
            !transaction.expired?(now: model.database_now)
          raise Denied.new(
            "ceremony is unavailable",
            code: transaction.unavailable_refusal_code(
              expected_purposes: [expected_intent.to_s],
              now: model.database_now,
            ),
          )
        end

        transaction
      end
    rescue KeyError, ActiveRecord::RecordNotFound
      raise Denied.new("admission transaction missing", code: "invalid_admission")
    end

    def read_result!(raw_code:, surface:, transaction_ref:, expected_intent:, store: default_store)
      unless raw_code.is_a?(String) && raw_code.present? && transaction_ref.is_a?(String) && transaction_ref.present?
        raise Denied.new("admission binding mismatch", code: "invalid_admission")
      end

      purpose = result_purpose_for(expected_intent)
      payload = store.read(raw_code, purpose: purpose)
      raise Denied.new("admission missing", code: "invalid_admission") if payload.blank?

      validate_payload!(payload, surface: surface)
      raise Denied.new(
        "admission purpose mismatch",
        code: "invalid_admission",
      ) unless payload.fetch("purpose") == purpose
      raise Denied.new(
        "admission binding mismatch",
        code: "invalid_admission",
      ) unless payload.fetch("subject_ref") == transaction_ref.to_s

      transaction = result_transaction!(
        surface: surface, transaction_ref: transaction_ref,
        expected_intent: expected_intent,
      )
      generation = Integer(payload.fetch("result_generation").to_s, 10)
      digest = Valkey::AuthState::OpaqueAdmissionStore.digest_for(purpose:, raw_code: raw_code)
      raise Denied.new(
        "admission binding mismatch",
        code: "invalid_admission",
      ) unless transaction.result_delivery_matches?(
        result_digest: digest,
        result_generation: generation,
      )

      payload
    rescue KeyError, ArgumentError
      raise Denied.new("admission rejected", code: "invalid_admission")
    end

    def read_result_reference!(reference:, surface:, transaction_ref:, expected_intent:, store: default_store)
      unless reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN) &&
          transaction_ref.is_a?(String) && transaction_ref.present?
        raise Denied.new("admission binding mismatch", code: "invalid_admission")
      end

      purpose = result_purpose_for(expected_intent)
      payload = store.read_reference!(reference:, purposes: [purpose])
      raise Denied.new("admission missing", code: "invalid_admission") if payload.blank?

      validate_payload!(payload, surface: surface)
      raise Denied.new("admission purpose mismatch", code: "invalid_admission") unless
        payload.fetch("purpose") == purpose
      raise Denied.new("admission binding mismatch", code: "invalid_admission") unless
        payload.fetch("subject_ref") == transaction_ref.to_s

      transaction = result_transaction!(
        surface: surface, transaction_ref: transaction_ref, expected_intent: expected_intent,
      )
      generation = Integer(payload.fetch("result_generation").to_s, 10)
      raise Denied.new("admission binding mismatch", code: "invalid_admission") unless
        payload.fetch("result_digest") == transaction.result_digest &&
          transaction.session_ref.present? && payload.fetch("ceremony_session_ref") == transaction.session_ref &&
          transaction.result_delivery_matches?(
            result_digest: payload.fetch("result_digest"),
            result_generation: generation,
          )

      payload
    rescue KeyError, ArgumentError
      raise Denied.new("admission rejected", code: "invalid_admission")
    end

    def consume_result_reference!(reference:, surface:, transaction_ref:, expected_intent:, store: default_store)
      payload = read_result_reference!(
        reference:, surface:, transaction_ref:, expected_intent:, store:,
      )
      generation = Integer(payload.fetch("result_generation").to_s, 10)
      result = store.consume_reference!(
        reference:,
        purposes: [result_purpose_for(expected_intent)],
        expected: {
          actor_type: SURFACE_ACTOR.fetch(surface.to_s),
          surface: surface.to_s,
          subject_ref: transaction_ref.to_s,
          ceremony_session_ref: payload.fetch("ceremony_session_ref"),
          result_generation: generation,
          result_digest: payload.fetch("result_digest"),
        },
        tombstone_ttl: OidcAuthorizationTransactionable::RESULT_TTL,
      )
      raise Denied.new("admission result missing", code: "invalid_admission") if result.missing?
      raise Denied.new("admission result replay", code: "admission_replay") if result.replay?
      raise Denied.new("admission result binding mismatch", code: "invalid_admission") if result.binding_mismatch?
      raise Denied.new("admission result rejected", code: "invalid_admission") unless result.success?

      consumed_payload = result.payload
      unless consumed_payload.is_a?(Hash) &&
          consumed_payload.slice(
            "reference", "purpose", "subject_ref", "ceremony_session_ref",
            "result_generation", "result_digest",
          ) ==
              payload.slice(
                "reference", "purpose", "subject_ref", "ceremony_session_ref",
                "result_generation", "result_digest",
              )
        raise Denied.new("admission result changed during consumption", code: "invalid_admission")
      end

      payload
    rescue KeyError, ArgumentError
      raise Denied.new("admission result rejected", code: "invalid_admission")
    end

    def register_result_and_issue!(surface:, login_challenge:, actor:, session_ref:, auth_method:, acr: nil,
                                   authentication_event_at: nil, ceremony_session_ref: nil,
                                   store: default_store)
      transaction = OidcAuthorizationTransactionCoordinator.model_for(surface).find_by!(
        surface: surface,
        login_challenge: login_challenge,
      )
      if transaction.authenticated?
        raise Denied.new(
          "authentication actor mismatch",
          code: "session_binding_mismatch",
        ) unless transaction.actor_ref == actor.public_id
      else
        transaction = OidcAuthorizationTransactionCoordinator.register_result!(
          surface: surface,
          login_challenge: login_challenge,
          actor: actor,
          session_ref: session_ref,
          auth_method: auth_method,
          acr: acr,
          authentication_event_at: authentication_event_at,
        ).transaction
      end

      issue_result!(transaction: transaction, ceremony_session_ref: ceremony_session_ref, store: store)
    end

    def ceremony_session_class(surface)
      CEREMONY_SESSION.fetch(surface.to_s)
    end

    def base_fapi_authorization_parent?(transaction, surface:)
      realm = BasePushedAuthorizationConsumer::REALMS.fetch(surface)
      return false unless transaction && transaction.surface == surface &&
        transaction.response_type == "code"

      client = OidcClientRegistry.find(transaction.client_id)
      return false unless OidcClientRegistry.par_client?(client, resource_type: realm.resource_type) &&
        OidcClientRegistry.valid_redirect_uri?(
          client.client_id, transaction.redirect_uri, resource_type: realm.resource_type,
        )

      issuer = OidcIssuer.for_resource_type(realm.resource_type)
      realm.connection.connected_to(role: :writing) do
        realm.context.exists?(transaction_id: transaction.id, issuer:, realm: surface)
      end
    end

    def client_supplied_binding_proof?(parameters)
      CLIENT_BINDING_PROOF_PARAMS.any? { |key| parameters.key?(key) || parameters.key?(key.to_sym) }
    end

    def with_admission_binding_lock!(binding, &)
      token =
        binding.class.connection_owner.connected_to(role: :writing) do
          admission_base_token_record(binding)
        end
      if binding.base_token_id.present? && !token
        raise Denied.new("Base session is unavailable", code: "session_expired")
      end

      if binding.purpose == "step_up_handoff" && token
        proof = step_up_account_proof!(token)
        return with_admission_ticket_locks!(binding, token, app_account_proof: proof, &)
      end

      if app_authentication_root?(binding, token)
        proof = app_admission_account_proof!(token)
        return with_admission_ticket_locks!(binding, token, app_account_proof: proof, &)
      end

      if token
        actor = admission_root_actor(token)
        actor.class.connection_class_for_self.connected_to(role: :writing) do
          actor.with_lock do
            raise Denied.new("Base actor is unavailable", code: "authorization_denied") unless actor.login_allowed?

            with_admission_ticket_locks!(binding, token, &)
          end
        end
      else
        with_admission_ticket_locks!(binding, nil, &)
      end
    end

    def admission_binding_model(surface)
      ADMISSION_BINDING.fetch(surface.to_s)
    rescue KeyError
      raise Denied.new("unsupported admission surface", code: "malformed_request")
    end

    def find_admission_binding!(surface:, reference:)
      raise Denied.new("admission reference is invalid", code: "invalid_admission") unless
        reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)

      admission_binding_model(surface).connection_owner.connected_to(role: :writing) do
        admission_binding_model(surface).preload(:authorization_transaction).find_by!(entry_ref: reference)
      end
    rescue ActiveRecord::RecordNotFound
      raise Denied.new("admission binding missing", code: "invalid_admission")
    end

    def find_admission_binding_by_confirmation!(surface:, reference:)
      raise Denied.new("confirmation reference is invalid", code: "invalid_admission") unless
        reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)

      admission_binding_model(surface).connection_owner.connected_to(role: :writing) do
        admission_binding_model(surface).find_by!(confirmation_ref: reference)
      end
    rescue ActiveRecord::RecordNotFound
      raise Denied.new("admission binding missing", code: "invalid_admission")
    end

    # Serialize a browser action with Visa's switch and finalization writers. The lock order is
    # authorization parent, admission binding, then the admitted Auth ceremony.
    def with_live_authentication_admission!(binding:, ceremony_session_id:)
      transaction = binding.authorization_transaction
      surface = transaction.surface
      binding_model = admission_binding_model(surface)
      unless binding.is_a?(binding_model) && binding.purpose == "authentication_handoff"
        raise Denied.new("authentication admission is unavailable", code: "invalid_admission")
      end

      session_model = ceremony_session_class(surface)
      binding_model.connection_owner.connected_to(role: :writing) do
        binding_model.transaction do
          locked_transaction = transaction.class.lock.find(transaction.id)
          locked_binding = binding_model.lock.find(binding.id)
          locked_ceremony = session_model.lock.find(ceremony_session_id)
          decision_time = binding_model.database_now
          validate_live_authentication_admission!(
            binding: locked_binding, transaction: locked_transaction, ceremony: locked_ceremony, now: decision_time,
          )

          yield locked_binding, locked_transaction, locked_ceremony, decision_time
        end
      end
    end

    def handoff_purpose_for(intent)
      HANDOFF_PURPOSE.fetch(intent.to_s) { raise ArgumentError, "unsupported admission intent" }
    end

    def result_purpose_for(intent)
      RESULT_PURPOSE.fetch(intent.to_s) { raise ArgumentError, "unsupported admission intent" }
    end

    private

    private :handoff_purpose_for, :result_purpose_for

    def validate_live_authentication_admission!(binding:, transaction:, ceremony:, now:)
      unless binding.authorization_transaction_id == transaction.id && binding.purpose == "authentication_handoff" &&
          binding.redeemed? && binding.admitted_auth_ceremony_session_id == ceremony.id
        raise Denied.new("authentication admission changed", code: "invalid_admission")
      end
      raise Denied.new("sign-in path curfew has passed", code: "expired_admission") unless binding.curfew_at > now
      unless transaction.pending? && !transaction.expired?(now:) && !transaction.login_challenge_expired?(now:)
        raise Denied.new("authorization parent is unavailable", code: "invalid_admission")
      end
      unless ceremony.admitted? && ceremony.active?(now:) && ceremony.admission_purpose == "authentication_handoff" &&
          ceremony.authorization_transaction_ref == transaction.transaction_id
        raise Denied.new("admitted Auth ceremony is unavailable", code: "invalid_admission")
      end
    end

    def validate_cancellation_preparation!(transaction:, preparation:)
      unless preparation.is_a?(CancellationPreparation) &&
          preparation.transaction_ref == transaction.transaction_id && preparation.surface == transaction.surface &&
          preparation.reference.is_a?(String) && preparation.handoff.is_a?(String)
        raise ArgumentError, "cancellation preparation binding mismatch"
      end

      payload = decrypt_cancellation_handoff(preparation.handoff)
      unless payload.fetch("reference") == preparation.reference &&
          payload.fetch("transaction_ref") == transaction.transaction_id &&
          payload.fetch("surface") == transaction.surface
        raise ArgumentError, "cancellation preparation payload mismatch"
      end
    end

    def commit_prepared_cancellation!(transaction:, preparation:)
      now = transaction.class.database_now
      unless transaction.cancellation_handoff_available?(now:)
        raise Denied.new("cancellation is unavailable", code: "transaction_unavailable")
      end

      if transaction.cancellation_handoff_ref.present? || transaction.cancellation_handoff_ciphertext.present?
        unless transaction.cancellation_handoff_ref == preparation.reference &&
            transaction.cancellation_handoff_ciphertext == preparation.handoff
          raise Denied.new("cancellation handoff is already bound", code: "transaction_conflict")
        end
      else
        transaction = transaction.prepare_cancellation_handoff!(
          reference: preparation.reference, ciphertext: preparation.handoff,
        )
      end

      commit_authorization_cancellation!(transaction, preparation.handoff)
    end

    def prepare_result_delivery_with_curfew(transaction:, result_digest:, purpose:)
      unless purpose == "authentication_result"
        locked_transaction, generation = transaction.prepare_result_delivery!(
          result_digest:, ttl: OidcAuthorizationTransactionable::RESULT_TTL,
        )
        return [locked_transaction, generation, OidcAuthorizationTransactionable::RESULT_TTL]
      end

      binding_model = admission_binding_model(transaction.surface)
      binding_model.connection_owner.connected_to(role: :writing) do
        binding_model.transaction do
          locked_transaction = transaction.class.lock.find(transaction.id)
          binding = redeemed_authentication_bindings_for(binding_model, locked_transaction).lock.first
          unless binding
            prepared_transaction, generation = locked_transaction.prepare_result_delivery!(
              result_digest:, ttl: OidcAuthorizationTransactionable::RESULT_TTL,
            )
            next [prepared_transaction, generation, OidcAuthorizationTransactionable::RESULT_TTL]
          end

          now = binding_model.database_now
          remaining = binding.curfew_at - now
          raise Denied.new("sign-in path curfew has passed", code: "expired_admission") unless remaining.positive?

          ttl = [OidcAuthorizationTransactionable::RESULT_TTL, remaining].min
          prepared_transaction, generation = locked_transaction.prepare_result_delivery!(
            result_digest:, ttl:, expires_at_cap: binding.curfew_at,
          )
          [prepared_transaction, generation, ttl]
        end
      end
    end

    def redeemed_authentication_bindings_for(binding_model, transaction)
      redeemed_bindings_for(binding_model, transaction, purpose: "authentication_handoff")
    end

    def redeemed_bindings_for(binding_model, transaction, purpose: nil)
      attributes = binding_parent_attributes(transaction)
      attributes[:purpose] = purpose if purpose
      binding_model.where(attributes).where(status_id: AuthAdmissionBinding::REDEEMED_STATUS_ID)
        .order(redeemed_at: :desc, id: :desc)
    end

    def authentication_handoff_curfew_at(transaction)
      binding_model = admission_binding_model(transaction.surface)
      binding_model.connection_owner.connected_to(role: :writing) do
        redeemed_authentication_bindings_for(binding_model, transaction).pick(:curfew_at)
      end
    end

    def reuse_cancellation_handoff!(transaction:, store:, ceremony_session_ref:, ttl:, now:)
      reference = transaction.cancellation_handoff_ref
      handoff = transaction.cancellation_handoff_ciphertext
      unless reference.present? && handoff.present?
        raise Denied.new("cancellation handoff is incomplete", code: "transaction_conflict")
      end

      payload = decrypt_cancellation_handoff(handoff)
      unless payload.fetch("reference") == reference && payload.fetch("transaction_ref") == transaction.transaction_id
        raise Denied.new("cancellation handoff is inconsistent", code: "transaction_conflict")
      end

      unless transaction.canceled?
        ensure_cancellation_transport!(
          store: store, reference: reference, transaction: transaction, raw_code: payload.fetch("raw_code"),
          ceremony_session_ref: ceremony_session_ref, ttl: ttl, now: now,
        )
      end
      [reference, handoff]
    end

    def issue_binding_and_transport!(transaction:, purpose:, base_browser_nonce:, base_browser_digest: nil, base_token:,
                                     restart_of:, store:, after_ended_ceremonies: false, entry_intent: nil,
                                     switch_source_auth_session: nil, entry_ref: nil)
      model = admission_binding_model(transaction.surface)
      model.connection_owner.connected_to(role: :writing) do
        model.transaction do
          locked_transaction = transaction.class.lock.find(transaction.id)
          now = model.database_now
          binding = create_or_reuse_binding!(
            transaction: locked_transaction, surface: locked_transaction.surface, purpose: purpose,
            base_browser_nonce: base_browser_nonce, base_browser_digest: base_browser_digest,
            base_token: base_token, restart_of:, now:, after_ended_ceremonies:, entry_intent:,
            switch_source_auth_session:, entry_ref:,
          )
          code = issue_transport!(
            transaction: locked_transaction, surface: locked_transaction.surface, purpose: purpose,
            binding: binding, base_token: base_token, store: store, now:,
          )
          [binding, code]
        end
      end
    end

    # One read for every earlier ceremony of the parent, so a Switch costs the same query however many
    # Switches came before it. A missing ceremony row counts as not cancelled and keeps the refusal.
    def redeemed_ceremonies_all_cancelled?(redeemed, surface:)
      ceremonies = ceremony_session_class(surface)
        .where(id: redeemed.map(&:admitted_auth_ceremony_session_id))
        .index_by(&:id)
      redeemed.all? { |binding| ceremonies[binding.admitted_auth_ceremony_session_id]&.cancelled? }
    end

    def create_or_reuse_binding!(transaction:, surface:, purpose:, base_browser_nonce:, base_browser_digest: nil,
                                 base_token:,
                                 restart_of:, now:, after_ended_ceremonies: false, entry_intent: nil,
                                 switch_source_auth_session: nil, entry_ref: nil)
      model = admission_binding_model(surface)
      parent_attributes = binding_parent_attributes(transaction)
      validate_base_token!(transaction: transaction, surface: surface, base_token: base_token)
      resolved_intent = admission_entry_intent(transaction:, purpose:, entry_intent:)

      retire_restart_binding!(
        model:, transaction:, surface:, purpose:, base_browser_nonce:, base_token:, restart_of:,
      ) if restart_of.present?

      existing = find_active_binding(model, parent_attributes, purpose)
      if existing && switch_source_auth_session
        raise Denied.new("switch successor already exists", code: "transaction_conflict")
      end

      return reuse_active_binding!(
        existing, resolved_intent, base_token, surface, base_browser_nonce, base_browser_digest, now,
      ) if existing

      redeemed = find_redeemed_bindings(model, parent_attributes, purpose)
      ensure_redeemed_bindings_available!(redeemed, surface, after_ended_ceremonies)
      switch_source_binding!(redeemed, after_ended_ceremonies, switch_source_auth_session)
      create_binding!(
        model:, parent_attributes:, transaction:, surface:, purpose:, base_browser_nonce:, base_browser_digest:,
        base_token:, resolved_intent:, now:, redeemed:, after_ended_ceremonies:, entry_ref:,
      )
    rescue ActiveRecord::RecordInvalid => e
      raise unless e.record.is_a?(model) && e.record.errors.size == 1 &&
        (e.record.errors.of_kind?(:authorization_transaction_id, :taken) ||
         e.record.errors.of_kind?(:step_up_ceremony_transaction_id, :taken))

      retry
    rescue ActiveRecord::RecordNotUnique
      retry
    end

    def find_active_binding(model, parent_attributes, purpose)
      model.lock.find_by(
        parent_attributes.merge(purpose: purpose, status_id: AuthAdmissionBinding::ACTIVE_STATUS_IDS),
      )
    end

    def reuse_active_binding!(existing, resolved_intent, base_token, surface, base_browser_nonce,
                              base_browser_digest, now)
      unless existing.entry_intent == resolved_intent
        raise Denied.new("live admission opens another flow", code: "invalid_admission")
      end

      ensure_binding_token_matches!(existing, base_token)
      ensure_binding_browser_proof_matches!(
        existing, surface:, nonce: base_browser_nonce, digest: base_browser_digest,
      )
      return existing unless existing.expired?(now: now)

      raise Denied.new("admission expired; explicit restart is required", code: "expired_admission")
    end

    def find_redeemed_bindings(model, parent_attributes, purpose)
      model.where(parent_attributes.merge(purpose: purpose))
        .where(status_id: [AuthAdmissionBinding::REDEEMED_STATUS_ID, AuthAdmissionBinding::SWITCHED_STATUS_ID]).to_a
    end

    def ensure_redeemed_bindings_available!(redeemed, surface, after_ended_ceremonies)
      return unless redeemed.any? && !(after_ended_ceremonies && redeemed_ceremonies_all_cancelled?(redeemed, surface:))

      raise Denied.new("admission redeemed; explicit cancel-and-start is required", code: "invalid_admission")
    end

    def switch_source_binding!(redeemed, after_ended_ceremonies, switch_source_auth_session)
      if after_ended_ceremonies
        switch_source =
          redeemed.find do |binding|
            binding.redeemed? && binding.admitted_auth_ceremony_session_id == switch_source_auth_session&.id
          end
        unless switch_source && switch_source_auth_session
          raise Denied.new("switch source binding is unavailable", code: "invalid_admission")
        end

        switch_source.switch!(auth_session: switch_source_auth_session)
      elsif switch_source_auth_session
        raise Denied.new("unexpected switch source ceremony", code: "invalid_admission")
      end
    end

    def create_binding!(model:, parent_attributes:, transaction:, surface:, purpose:, base_browser_nonce:,
                        base_browser_digest:, base_token:, resolved_intent:, now:, redeemed:,
                        after_ended_ceremonies:, entry_ref: nil)
      curfew_at = admission_curfew_at(redeemed:, now:, after_ended_ceremonies:)
      entry_ref ||= SecureRandom.uuid
      expiry = admission_binding_expiry(transaction:, purpose:, curfew_at:, now:)
      digest = base_browser_digest || AuthAdmissionBinding.browser_digest(
        surface: surface, entry_ref: entry_ref, nonce: base_browser_nonce,
      )
      binding = model.create!(
        parent_attributes.merge(
          entry_ref: entry_ref,
          purpose: purpose,
          base_token_id: base_token&.id,
          base_browser_digest: digest,
          entry_intent: resolved_intent,
          curfew_at: curfew_at,
          expires_at: expiry,
          created_at: now,
          updated_at: now,
        ),
      )
      cover_sign_in_path_curfew!(transaction, curfew_at) if purpose == "authentication_handoff"
      binding
    end

    def admission_binding_expiry(transaction:, purpose:, curfew_at:, now:)
      expiry_bounds = [transaction_expiry(transaction), now + admission_transport_ttl(purpose)]
      expiry_bounds << curfew_at if purpose == "authentication_handoff"
      expiry_bounds.compact.min
    end

    # WU-06 / REQ-CURFEW: the OIDC transaction and its login challenge never end the Sign-in path before
    # the attempt's curfew, so the post-curfew exit still finds its redirect_uri. The curfew itself is
    # enforced separately (AdmissionCurfewValue); this only removes the earlier end.
    def cover_sign_in_path_curfew!(transaction, curfew_at)
      attributes = {
        expires_at: [transaction.expires_at, curfew_at].max,
        login_challenge_expires_at: [transaction.login_challenge_expires_at, curfew_at].max,
      }
      transaction.update!(attributes) if attributes.any? { |name, value| transaction.public_send(name) != value }
    end

    def admission_entry_intent(transaction:, purpose:, entry_intent:)
      case purpose
      when *AuthAdmissionBinding::PARENT_PURPOSES.fetch(:authorization_transaction)
        AuthEntryIntentResolver.call(prompt: transaction.oidc_prompt, entry_intent: entry_intent)
      when *AuthAdmissionBinding::PARENT_PURPOSES.fetch(:step_up_ceremony_transaction)
        "not_applicable"
      else
        raise Denied.new("unsupported admission purpose", code: "invalid_admission")
      end
    end

    def admission_curfew_at(redeemed:, now:, after_ended_ceremonies:)
      return now + AuthAdmissionBinding::CURFEW_DURATION unless after_ended_ceremonies
      raise Denied.new("switch admission has no original binding", code: "invalid_admission") if redeemed.empty?

      deadlines = redeemed.map(&:curfew_at)
      deadlines.uniq!
      raise AuthAdmissionBinding::InvalidTransition, "switch bindings disagree on curfew" unless deadlines.one?

      curfew_at = deadlines.fetch(0)
      raise Denied.new("sign-in path curfew has passed", code: "expired_admission") unless now < curfew_at

      curfew_at
    end

    def retire_restart_binding!(model:, transaction:, surface:, purpose:, base_browser_nonce:, base_token:,
                                restart_of:)
      validate_admission_reference!(restart_of, label: "restart reference")
      binding = model.lock.find_by!(entry_ref: restart_of)
      unless binding_parent_matches?(binding, transaction) &&
          binding.purpose == purpose && !binding.redeemed? && !binding.retired? && !binding.switched?
        raise Denied.new("admission restart is unavailable", code: "invalid_admission")
      end

      expected_digest = AuthAdmissionBinding.browser_digest(
        surface:, entry_ref: binding.entry_ref, nonce: base_browser_nonce,
      )
      unless binding.base_browser_digest == expected_digest && binding.base_token_id == base_token&.id
        raise Denied.new("admission restart browser binding mismatch", code: "session_binding_mismatch")
      end

      binding.retire!
    rescue ActiveRecord::RecordNotFound
      raise Denied.new("admission restart binding missing", code: "invalid_admission")
    end

    def validate_admission_reference!(reference, label:)
      return if reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)

      raise Denied.new("#{label} is invalid", code: "invalid_admission")
    end

    def binding_parent_matches?(binding, transaction)
      case transaction
      when ClientOidcAuthorizationTransaction, OperatorOidcAuthorizationTransaction
        binding.authorization_transaction_id == transaction.id
      when ClientStepUpCeremonyTransaction, OperatorStepUpCeremonyTransaction
        binding.step_up_ceremony_transaction_id == transaction.id
      else
        false
      end
    end

    def ensure_cancellation_transport!(store:, reference:, transaction:, raw_code:, ceremony_session_ref:, ttl:, now:)
      store.restore_reference!(
        reference: reference, purpose: CANCELLATION_PURPOSE,
        actor_type: SURFACE_ACTOR.fetch(transaction.surface), surface: transaction.surface,
        subject_ref: transaction.transaction_id, ceremony_session_ref: ceremony_session_ref,
        raw_code: raw_code, ttl: ttl, now: now,
      )
    end

    def issue_transport!(transaction:, surface:, purpose:, binding:, base_token:, store:, now:)
      ttl = admission_transport_ttl_capped_by_curfew(purpose:, binding:, now:)
      arguments = {
        purpose: purpose,
        actor_type: SURFACE_ACTOR.fetch(surface.to_s),
        surface: surface.to_s,
        subject_ref: transaction_subject_reference(transaction),
        base_session_ref: base_token&.public_id,
        reference: binding.entry_ref,
      }
      store.issue!(**arguments, ttl:)
    rescue Umaxica::Valkey::OperationError => e
      raise unless e.message == "admission code key collision"

      store.reissue_reference!(
        **arguments.except(:reference).merge(
          reference: binding.entry_ref, ttl:,
        ),
      )
    end

    def admission_transport_ttl_capped_by_curfew(purpose:, binding:, now:)
      ttl = admission_transport_ttl(purpose)
      return ttl unless purpose.to_s == "authentication_handoff"

      remaining = binding.curfew_at - now
      raise Denied.new("sign-in path curfew has passed", code: "expired_admission") unless remaining.positive?

      [ttl, remaining].min
    end

    def admission_transport_ttl(purpose)
      return CONTINUATION_TTL if AuthAdmissionBinding::PARENT_PURPOSES.values.flatten.include?(purpose.to_s)

      Valkey::AuthState::OpaqueAdmissionStore::CODE_TTL
    end

    def cancellation_handoff_encryptor
      key = Rails.application.key_generator.generate_key(
        "base-auth-cancellation-handoff", ActiveSupport::MessageEncryptor.key_len,
      )
      ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON)
    end

    def decrypt_cancellation_handoff(handoff)
      raw = cancellation_handoff_encryptor.decrypt_and_verify(handoff)
      payload = JSON.parse(raw)
      raise TypeError unless payload.is_a?(Hash) && payload.fetch("version") == CANCELLATION_HANDOFF_VERSION

      expires_at = Time.zone.iso8601(payload.fetch("expires_at"))
      raise ArgumentError if expires_at <= Time.current

      payload
    end

    # Only a pending App parent with the neutral `authentication` intent can switch: a fixed
    # sign_in or sign_up intent would need an intent change, which D06 forbids. prompt=login keeps
    # Sign In.
    def validate_switch_target!(transaction:, target:)
      decision_time = transaction.class.database_now
      pending = transaction.pending?
      # Org has no public Sign Up (D06), so an Org parent never switches.
      neutral = transaction.intent == "authentication" && transaction.surface != "org"
      login_only = target == "sign_up" && transaction.oidc_prompt == "login"
      unless SWITCH_TARGETS.include?(target) && pending && !transaction.expired?(now: decision_time) && neutral &&
          !login_only
        raise Denied.new("switch is unavailable", code: "invalid_admission")
      end
    end

    def switch_handoff_encryptor
      key = Rails.application.key_generator.generate_key("base-auth-switch-handoff", ActiveSupport::MessageEncryptor.key_len)
      ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON)
    end

    def decrypt_bound_cancellation_payload!(handoff:, surface:, transaction_ref:)
      unless handoff.is_a?(String) && handoff.present? && transaction_ref.is_a?(String) && transaction_ref.present?
        raise Denied.new("cancellation handoff is invalid", code: "invalid_admission")
      end

      payload = decrypt_cancellation_handoff(handoff)
      unless payload.fetch("surface") == surface.to_s && payload.fetch("transaction_ref") == transaction_ref.to_s
        raise Denied.new("cancellation handoff binding mismatch", code: "return_binding_mismatch")
      end

      reference = payload.fetch("reference")
      unless reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)
        raise Denied.new("cancellation reference is invalid", code: "invalid_admission")
      end

      payload
    end

    def verify_stored_cancellation_handoff!(transaction:, reference:, handoff:)
      expected_reference = transaction.cancellation_handoff_ref
      return if expected_reference.present? && expected_reference == reference &&
        transaction.cancellation_handoff_ciphertext.present? &&
        ActiveSupport::SecurityUtils.secure_compare(transaction.cancellation_handoff_ciphertext, handoff)

      raise Denied.new("cancellation handoff binding mismatch", code: "return_binding_mismatch")
    end

    def authorization_transaction_for_exit(surface:, transaction_ref:)
      model = OidcAuthorizationTransactionCoordinator.model_for(surface)
      model.connection_owner.connected_to(role: :writing) do
        model.find_by!(transaction_id: transaction_ref, surface: surface.to_s)
      end
    rescue ArgumentError, ActiveRecord::RecordNotFound
      raise Denied.new("cancellation transaction missing", code: "invalid_admission")
    end

    def step_up_transaction_for(surface:, transaction_ref:)
      model = STEP_UP_TRANSACTION.fetch(surface.to_s)
      model.connection_owner.connected_to(role: :writing) do
        model.find_by!(transaction_id: transaction_ref, surface: surface.to_s)
      end
    rescue KeyError, ActiveRecord::RecordNotFound
      raise Denied.new("cancellation transaction missing", code: "invalid_admission")
    end

    def binding_parent_attributes(transaction)
      case transaction
      when ClientOidcAuthorizationTransaction, OperatorOidcAuthorizationTransaction
        { authorization_transaction_id: transaction.id }
      when ClientStepUpCeremonyTransaction, OperatorStepUpCeremonyTransaction
        { step_up_ceremony_transaction_id: transaction.id }
      else
        raise Denied.new("unsupported admission parent", code: "malformed_request")
      end
    end

    def transaction_subject_reference(transaction)
      case transaction
      when ClientOidcAuthorizationTransaction, OperatorOidcAuthorizationTransaction,
           ClientStepUpCeremonyTransaction, OperatorStepUpCeremonyTransaction
        transaction.transaction_id
      else
        raise Denied.new("unsupported admission parent", code: "malformed_request")
      end
    end

    def transaction_expiry(transaction)
      case transaction
      when ClientOidcAuthorizationTransaction, OperatorOidcAuthorizationTransaction
        [transaction.expires_at, transaction.login_challenge_expires_at].compact.min
      when ClientStepUpCeremonyTransaction, OperatorStepUpCeremonyTransaction
        transaction.expires_at
      else
        raise Denied.new("unsupported admission parent", code: "malformed_request")
      end
    end

    def validate_base_token!(transaction:, surface:, base_token:)
      expected_class = {
        "app" => ClientToken,
        "org" => OperatorToken,
      }.fetch(surface.to_s)
      allowed_without_token =
        case transaction
        when ClientOidcAuthorizationTransaction, OperatorOidcAuthorizationTransaction
          true
        else
          false
        end
      return if base_token.nil? && allowed_without_token
      return if base_token.is_a?(expected_class)

      raise Denied.new("Base token binding is invalid", code: "session_binding_mismatch")
    end

    def ensure_binding_token_matches!(binding, base_token)
      return if binding.base_token_id == base_token&.id

      raise Denied.new("Base token binding is invalid", code: "session_binding_mismatch")
    end

    def ensure_binding_browser_matches!(binding, surface:, nonce:)
      digest = AuthAdmissionBinding.browser_digest(surface: surface, entry_ref: binding.entry_ref, nonce: nonce)
      return if ActiveSupport::SecurityUtils.secure_compare(binding.base_browser_digest, digest)

      raise Denied.new("Base browser binding is invalid", code: "session_binding_mismatch")
    end

    def ensure_binding_browser_proof_matches!(binding, surface:, nonce:, digest:)
      return ensure_binding_browser_matches!(binding, surface:, nonce:) if digest.nil?
      return if digest.is_a?(String) && digest.match?(/\A[0-9a-f]{64}\z/) &&
        ActiveSupport::SecurityUtils.secure_compare(binding.base_browser_digest, digest)

      raise Denied.new("Base browser binding is invalid", code: "session_binding_mismatch")
    end

    def validate_browser_proof!(base_browser_nonce:, base_browser_digest:)
      valid_nonce = base_browser_nonce.is_a?(String) && base_browser_nonce.present?
      valid_digest = base_browser_digest.is_a?(String) && base_browser_digest.match?(/\A[0-9a-f]{64}\z/)
      return if valid_nonce ^ valid_digest

      raise Denied.new("Base browser binding proof is invalid", code: "session_binding_mismatch")
    end

    def validate_entry_binding!(reference:, surface:, allowed_purposes:, binding:, raw_auth_sid:,
                                app_account_proof: nil)
      model = admission_binding_model(surface)
      unless reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN) &&
          binding.is_a?(model) && binding.entry_ref == reference && binding.live? &&
          binding.confirmed? && binding.attached?
        raise Denied.new("admission binding is unavailable", code: "invalid_admission")
      end

      unless allowed_purposes.include?(binding.purpose)
        raise Denied.new("admission purpose mismatch", code: "invalid_admission")
      end

      validate_sign_in_path_curfew!(binding)
      validate_admission_parent!(binding)

      unless raw_auth_sid.is_a?(String) && raw_auth_sid.present?
        raise Denied.new("Auth ceremony session is missing", code: "session_binding_mismatch")
      end

      auth_session = model.auth_admission_session_class.find_active_by_raw_sid(raw_auth_sid)
      unless auth_session && auth_session.id == binding.auth_ceremony_session_id
        raise Denied.new("Auth ceremony session does not match binding", code: "session_binding_mismatch")
      end

      validate_admission_root!(binding, app_account_proof:)
    rescue ArgumentError, ActiveRecord::RecordNotFound
      raise Denied.new("Auth ceremony session is invalid", code: "session_binding_mismatch")
    end

    def validate_sign_in_path_curfew!(binding)
      return unless binding.purpose == "authentication_handoff"

      binding.class.connection_owner.connected_to(role: :writing) do
        binding.class.transaction do
          locked_binding = binding.class.lock.find(binding.id)
          unless AdmissionCurfewValue.for(locked_binding).within?
            raise Denied.new("sign-in path curfew has passed", code: "expired_admission")
          end
        end
      end
    end

    # A parent that cannot be loaded is an unavailable admission, not a server error: the refusal
    # must stay the generic one whatever state the reference is in.
    def validate_admission_parent!(binding)
      parent = admission_parent_record(binding)
      now = parent&.class&.database_now
      available =
        case binding.parent_kind
        when :authorization_transaction
          parent.present? && parent.pending? && !parent.expired?(now:) &&
          !parent.login_challenge_expired?(now:)
        when :step_up_ceremony_transaction
          parent.present? && %w(pending verified).include?(parent.status) && !parent.expired?(now:)
        else
          false
        end
      raise Denied.new("admission parent is unavailable", code: "invalid_admission") unless available
    end

    def admission_parent_record(binding)
      case binding
      when ClientAuthAdmissionBinding
        admission_parent_record_for_surface(
          binding.parent_kind,
          authorization_transaction_id: binding.authorization_transaction_id,
          step_up_ceremony_transaction_id: binding.step_up_ceremony_transaction_id,
          authorization_transaction_class: ClientOidcAuthorizationTransaction,
          step_up_ceremony_transaction_class: ClientStepUpCeremonyTransaction,
        )
      when OperatorAuthAdmissionBinding
        admission_parent_record_for_surface(
          binding.parent_kind,
          authorization_transaction_id: binding.authorization_transaction_id,
          step_up_ceremony_transaction_id: binding.step_up_ceremony_transaction_id,
          authorization_transaction_class: OperatorOidcAuthorizationTransaction,
          step_up_ceremony_transaction_class: OperatorStepUpCeremonyTransaction,
        )
      else
        raise Denied.new("admission binding is invalid", code: "invalid_admission")
      end
    end

    def admission_parent_record_for_surface(
      parent_kind,
      authorization_transaction_id:,
      step_up_ceremony_transaction_id:,
      authorization_transaction_class:,
      step_up_ceremony_transaction_class:
    )
      case parent_kind
      when :authorization_transaction
        authorization_transaction_class.find_by(id: authorization_transaction_id)
      when :step_up_ceremony_transaction
        step_up_ceremony_transaction_class.find_by(id: step_up_ceremony_transaction_id)
      else
        raise Denied.new("admission parent is invalid", code: "invalid_admission")
      end
    end

    def admission_base_token_record(binding)
      return if binding.base_token_id.nil?

      case binding
      when ClientAuthAdmissionBinding, OperatorAuthAdmissionBinding
        binding.association(:base_token).tap { |owner| owner.reset_scope }.scope.take
      else raise Denied.new("admission binding is invalid", code: "invalid_admission")
      end
    end

    def admission_device_session_record(token)
      return if token.device_session_id.nil?

      case token
      when ClientToken then ClientDeviceSession.find_by(id: token.device_session_id)
      when OperatorToken then OperatorDeviceSession.find_by(id: token.device_session_id)
      else raise Denied.new("Base token is invalid", code: "session_binding_mismatch")
      end
    end

    def validate_admission_root!(binding, app_account_proof: nil)
      return if binding.base_token_id.nil?

      token = admission_base_token_record(binding)
      raise Denied.new("Base session is unavailable", code: "session_expired") unless token

      device = admission_device_session_record(token)
      raise Denied.new("Base device session is unavailable", code: "session_expired") unless device

      if binding.purpose == "step_up_handoff"
        proof = app_account_proof || step_up_account_proof!(token)
        return token.class.transaction { validate_step_up_admission_root!(binding, token, proof) }
      end

      validate_step_up_root_context!(binding, token) if binding.parent_kind == :step_up_ceremony_transaction
      if token.active_status?(token.class.database_now) && device.usable? && device.current_refresh_token_id == token.id
        if app_authentication_root?(binding, token)
          proof = app_account_proof || app_admission_account_proof!(token)
          return proof if valid_app_admission_account_proof?(proof, token)
        elsif admission_root_actor(token).login_allowed?
          return
        end
      end

      raise Denied.new("Base session is unavailable", code: "session_expired")
    end

    def step_up_account_proof!(token)
      realm = token.is_a?(ClientToken) ? :app : :org
      result = ClientAuthApiClient.new(realm:).call(
        operation: "step_up_account_status", attributes: { sub: token.subject_public_id },
      )
      return result.claims if result.verified? && result.claims["result"] == "verified"

      raise Denied.new("step-up account unavailable", code: "authorization_denied")
    end

    def validate_step_up_admission_root!(binding, token, proof)
      ceremony = admission_parent_record(binding)
      resource_type = token.is_a?(ClientToken) ? "client" : "operator"
      model = token.is_a?(ClientToken) ? ClientOidcStepUpBinding : OperatorOidcStepUpBinding
      grant_id = model.where(step_up_ceremony_transaction_id: ceremony.id).pick(:grant_id) if ceremony
      client_id = token.is_a?(ClientToken) ? "base-app-ww" : "base-org-ww"
      live = BaseStepUpSessionBinding.call(resource_type:, client_id:, current_root: token)
      if live && live.grant.id == grant_id && ceremony.actor_ref == token.subject_public_id &&
          ceremony.session_ref == token.public_id && ceremony.token_binding == token.public_id &&
          ceremony.require_session_binding && proof && proof["sub"] == token.subject_public_id &&
          proof["exp"] > token.class.database_now.to_i &&
          (resource_type == "operator" || proof["authentication_epoch"] == token.authentication_epoch)
        return proof
      end

      raise Denied.new("step-up session unavailable", code: "session_binding_mismatch")
    end

    def app_authentication_root?(binding, token)
      token.is_a?(ClientToken) && binding.purpose == "authentication_handoff" &&
        binding.parent_kind == :authorization_transaction
    end

    def app_admission_account_proof!(token)
      result = ClientAuthApiClient.new.call(
        operation: "admission_account_status", attributes: { sub: token.subject_public_id },
      )
      unless result.verified?
        raise GovernanceLookupUnavailableError, "Governance admission account status is unavailable"
      end

      result.claims
    end

    def valid_app_admission_account_proof?(proof, token)
      proof.fetch("exp") > Time.current.to_i && proof["result"] == "verified" &&
        proof["sub"] == token.subject_public_id && proof["authentication_epoch"].eql?(token.authentication_epoch)
    end

    def result_root_context_matches?(binding, transaction, token)
      return true if binding.base_token_id == token&.id
      if binding.base_token_id.nil? && !transaction.consumed?
        return root_hidden_at_admission?(binding, transaction, token)
      end
      if binding.parent_kind == :authorization_transaction && transaction.intent == "sign_in" && !transaction.consumed?
        return refreshed_admission_root?(binding, token)
      end
      return false unless token && transaction.consumed?

      case transaction
      when ClientOidcAuthorizationTransaction, OperatorOidcAuthorizationTransaction
        transaction.base_finalized_at.present? && transaction.browser_session_ref == token.public_id &&
          transaction.actor_ref == admission_root_actor(token).public_id
      when ClientStepUpCeremonyTransaction, OperatorStepUpCeremonyTransaction
        transaction.purpose == "reauthentication" && binding.base_token_id.present? &&
          admission_base_token_record(binding)&.device_session_id == token.device_session_id &&
          transaction.actor_ref == admission_root_actor(token).public_id
      else
        false
      end
    end

    def refreshed_admission_root?(binding, token)
      return false unless token&.device_session_id

      # The result request can refresh the Visa root before checking the admission.
      admitted_root = admission_base_token_record(binding)
      admitted_root && admitted_root.class == token.class &&
        admitted_root.device_session_id == token.device_session_id &&
        admitted_root.subject_public_id == token.subject_public_id
    end

    # The Visa root cookie is SameSite=Strict: an authorization reached through a cross-site redirect
    # is admitted with no visible root, and the same-origin result POST then presents the root the
    # browser already held. Accept only a root of the actor this authorization authenticated; the
    # finalizer replaces it instead of issuing another session.
    def root_hidden_at_admission?(binding, transaction, token)
      return false unless token
      return false unless binding.parent_kind == :authorization_transaction

      actor = transaction.actor_ref
      actor.present? && ActiveSupport::SecurityUtils.secure_compare(token.subject_public_id.to_s, actor)
    end

    def validate_step_up_root_context!(binding, token)
      transaction = admission_parent_record(binding)
      return if transaction.actor_ref == admission_root_actor(token).public_id &&
        transaction.session_ref == token.public_id && transaction.token_binding == token.public_id &&
        transaction.require_session_binding

      raise Denied.new("step-up Base context mismatch", code: "session_binding_mismatch")
    end

    def admission_root_actor(token)
      case token
      when ClientToken, OperatorToken
        raise GovernanceLookupUnavailableError, "Governance admission actor lookup is unavailable"
      else
        raise Denied.new("Base token is invalid", code: "session_binding_mismatch")
      end
    end

    def with_admission_ticket_locks!(binding, token, app_account_proof: nil, &)
      binding.class.connection_owner.connected_to(role: :writing) do
        binding.class.transaction do
          if token
            device_session = admission_device_session_record(token)
            raise Denied.new("Base device session is missing", code: "session_expired") unless device_session

            device_session.with_lock do
              token.with_lock { with_admission_parent_lock!(binding, app_account_proof:, &) }
            end
          else
            with_admission_parent_lock!(binding, &)
          end
        end
      end
    end

    def with_admission_parent_lock!(binding, app_account_proof: nil)
      parent = admission_parent_record(binding)
      raise Denied.new("admission parent is missing", code: "invalid_admission") unless parent

      parent.with_lock do
        binding.with_lock do
          ids = [binding.auth_ceremony_session_id, binding.admitted_auth_ceremony_session_id].compact
          ids.uniq!
          binding.class.auth_admission_session_class.where(id: ids).order(:id).lock.load
          validate_admission_parent!(binding) unless binding.redeemed?
          validate_admission_root!(binding, app_account_proof:)
          yield binding, parent
        end
      end
    end

    def validate_entry_parent_intent!(binding, expected_intent)
      parent = admission_parent_record(binding)
      actual =
        case binding.parent_kind
        when :authorization_transaction
          if binding.purpose == "authentication_handoff"
            AuthEntryIntentResolver.call(prompt: parent.oidc_prompt, entry_intent: binding.entry_intent)
          else
            parent.intent
          end
        when :step_up_ceremony_transaction then parent.purpose
        else raise Denied.new("admission parent missing", code: "invalid_admission")
        end
      return if actual == expected_intent.to_s

      raise Denied.new("admission parent intent mismatch", code: "invalid_admission")
    end

    def validate_entry_payload_binding!(payload:, binding:, expected_intent:)
      expected_purpose = handoff_purpose_for(expected_intent)
      unless payload.fetch("purpose") == expected_purpose && payload.fetch("reference") == binding.entry_ref
        raise Denied.new("admission binding mismatch", code: "invalid_admission")
      end
      unless payload.fetch("subject_ref") == binding_parent_reference(binding)
        raise Denied.new("admission parent mismatch", code: "invalid_admission")
      end
    rescue KeyError
      raise Denied.new("admission binding mismatch", code: "invalid_admission")
    end

    def binding_parent_reference(binding)
      case binding.parent_kind
      when :authorization_transaction, :step_up_ceremony_transaction
        admission_parent_record(binding).transaction_id
      else
        raise Denied.new("admission parent missing", code: "invalid_admission")
      end
    end

    def result_transaction!(surface:, transaction_ref:, expected_intent:)
      if TICKET_CEREMONY_PURPOSES.include?(expected_intent.to_s)
        model = STEP_UP_TRANSACTION.fetch(surface.to_s)
        model.connection_owner.connected_to(role: :writing) do
          transaction = model.find_by!(transaction_id: transaction_ref, surface: surface.to_s)
          raise Denied.new(
            "admission purpose mismatch",
            code: "invalid_admission",
          ) unless transaction.purpose == expected_intent.to_s

          transaction
        end
      else
        OidcAuthorizationTransactionCoordinator.find_by_transaction_id!(
          surface: surface, transaction_id: transaction_ref,
        )
      end
    rescue ActiveRecord::RecordNotFound
      raise Denied.new("admission transaction missing", code: "invalid_admission")
    end

    def validate_payload!(payload, surface:)
      raise Denied.new("admission rejected", code: "invalid_admission") if payload.blank?
      raise Denied.new(
        "admission surface mismatch",
        code: "invalid_admission",
      ) unless payload.fetch("surface").to_s == surface.to_s

      actor = SURFACE_ACTOR.fetch(surface.to_s)
      raise Denied.new(
        "admission actor mismatch",
        code: "invalid_admission",
      ) unless payload.fetch("actor_type").to_s == actor
    end

    def binding_expectations(surface:, subject_ref: nil)
      expected = {
        actor_type: SURFACE_ACTOR.fetch(surface.to_s),
        surface: surface.to_s,
      }
      expected[:subject_ref] = subject_ref.to_s if subject_ref.present?
      expected
    end

    def admission_reference_purposes(intent)
      [handoff_purpose_for(intent)]
    end

    def default_store
      Valkey::AuthState::OpaqueAdmissionStore.new
    end
  end
end
