# typed: false
# frozen_string_literal: true

class VisaAppOidcAuthorizationResultFinalizer
  Result = Data.define(
    :root_token, :refresh_token, :access_token, :access_expires_at, :authorization_code, :code_expires_at,
  )

  PendingResolution = Data.define(:sessions, :selections_required)
  ReservedSignIn = Data.define(:authorization_code)
  RESOLUTION_TTL = 15.minutes

  class Refused < StandardError
    attr_reader :reason_code

    public

    def initialize(reason_code, message)
      super(message)
      @reason_code = reason_code
    end
  end

  class Superseded < Refused; end

  class << self
    public

    def call!(transaction:, binding:, result_payload:, current_root:)
      new(transaction:, binding:, current_root:).call!(result_payload:)
    end

    def preview!(transaction:, binding:, current_root:)
      new(transaction:, binding:, current_root:).call!(mode: :preview)
    end

    def continue!(transaction:, binding:, current_root:, selected_session_refs:)
      new(transaction:, binding:, current_root:).call!(mode: :continue, selected_session_refs:)
    end

    def cancel!(transaction:, binding:, current_root:)
      new(transaction:, binding:, current_root:).call!(mode: :cancel)
    end
  end

  def initialize(transaction:, binding:, current_root:)
    @transaction = transaction
    @binding = binding
    @current_root = current_root
  end

  public

  def call!(mode: :initial, result_payload: nil, selected_session_refs: nil)
    decide!(mode:, result_payload:, selected_session_refs:)
  rescue Refused => e
    Rails.logger.warn(
      JitLogEvent.format(
        "visa.oidc.result.refused",
        realm: surface, reason_code: e.reason_code,
        transaction_ref_digest: Digest::SHA256.hexdigest(transaction.transaction_id),
      ),
    )
    raise
  end

  # The pending writer holds the subject lock and its reservation row.
  def activate_reserved_root!
    validate_request_profile!
    result = refresh = nil
    transaction.finalize_base! do |locked|
      binding_row = binding_model.lock.find(binding.id)
      validate_result_binding!(locked, binding_row)
      evidence = ceremony_model.lock.find(binding_row.admitted_auth_ceremony_session_id)
      now = locked.class.database_now
      validate_parent!(locked, now)
      refuse!("admission_expired", "sign-in path curfew has passed") unless now < binding_row.curfew_at

      epoch = validate_auth_session!(locked, evidence, now)
      refuse_if_account_stopped!(locked, epoch:)
      prior = root_model.active_status(now).find_by(
        id: binding_row.base_token_id, subject_public_id: locked.actor_ref, rotated_at: nil,
      )
      result, refresh =
        if prior
          replace_root!(prior, evidence, now, epoch)
        else
          create_root!(locked, evidence, now, epoch)
        end
      { status: :success, browser_session_ref: result.public_id }
    end
    [result, refresh]
  end

  def reserved_browser_credentials(root:, refresh:, now:)
    access, expires_at = issue_root_access_token!(root, transaction, now)
    Result.new(
      root_token: root, refresh_token: refresh, access_token: access, access_expires_at: expires_at,
      authorization_code: nil, code_expires_at: nil,
    )
  end

  private

  def refuse!(reason_code, message)
    raise Refused.new(reason_code, message)
  end

  def decide!(mode:, result_payload:, selected_session_refs:)
    refuse!(
      "binding_realm_mismatch",
      "authorization binding belongs to another realm",
    ) unless binding.is_a?(binding_model)
    if current_root && !current_root.is_a?(root_model)
      refuse!("browser_session_realm_mismatch", "Visa browser session belongs to another realm")
    end

    validate_request_profile!
    finalize_transaction!(mode, result_payload, selected_session_refs)
  rescue ActiveRecord::RecordInvalid => e
    refuse!("session_issuance_rejected", "root session or grant could not be created") if
      [root_model, device_model, code_model].any? { |model| e.record.is_a?(model) }

    raise
  rescue OidcAuthorizationCodeIssuance::LifetimeExhausted
    refuse!("code_lifetime_exhausted", "authorization code lifetime is exhausted")
  rescue RpSession::IssuanceRejected, OpAuthorityStopCommitter::Refused
    refuse!("browser_session_inactive", "Visa browser session is no longer active")
  rescue KeyError, ArgumentError, TypeError, ActiveRecord::RecordNotFound
    refuse!("authorization_evidence_unavailable", "authorization evidence is unavailable")
  end

  attr_reader :transaction, :binding, :current_root

  def org? = transaction.is_a?(OperatorOidcAuthorizationTransaction)

  def surface = org? ? "org" : "app"

  def client_profile = BasePushedAuthorizationConsumer::REALMS.fetch(surface)

  def resource_type = client_profile.resource_type

  def root_model = org? ? OperatorToken : ClientToken

  def device_model = org? ? OperatorDeviceSession : ClientDeviceSession

  def code_model = org? ? OperatorOidcAuthorizationCode : ClientOidcAuthorizationCode

  def binding_model = org? ? OperatorAuthAdmissionBinding : ClientAuthAdmissionBinding

  def ceremony_model = BaseAuthAdmissionCoordinator.ceremony_session_class(surface)

  def evidence_subject_and_epoch(session)
    if org?
      evidence = OperatorAuthCeremonyPasskeyEvidence.find_by(operator_auth_ceremony_session_id: session.id)
      [evidence&.subject_ref, evidence&.authentication_epoch]
    else
      [session.authentication_subject_ref, session.authentication_epoch]
    end
  end

  def resolution_model = ClientOidcSessionResolution

  def session_limit
    reservation_capacity_enabled? ? reservation_writer.capacity : ClientToken::MAX_SESSIONS_PER_USER
  end

  def pending_cutover?
    %w(authentication sign_in).include?(transaction.intent) &&
      transaction.client_id == "base-#{surface}-ww" && reservation_capacity_enabled?
  end

  def reservation_capacity_enabled? = FeatureFlags.enabled?(:base_sign_in_completion_available)

  def reservation_writer = BaseSignInReservationWriter.new(realm: surface)

  def reserve_result!(locked, binding_row, auth_session, now, prior_roots: [])
    reservation = reservation_writer.reserve!(
      authorization: locked, binding: binding_row, evidence: auth_session, now:, prior_roots:,
    )
    ReservedSignIn.new(authorization_code: "p_#{reservation.public_id}")
  rescue BaseSignInReservationWriter::Refused
    refuse!("session_capacity_full", "session capacity is not available")
  end

  def pending_capacity_used(locked, now)
    return 0 unless reservation_capacity_enabled?

    reservation_writer.pending_count(subject: locked.actor_ref, now:)
  end

  def finalize_transaction!(mode, payload, selected_session_refs)
    generation = Integer(payload.fetch("result_generation").to_s, 10) if mode == :initial
    if org?
      return OpBaseOrgRecord.connected_to(role: :writing) do
        OpBaseOrgRecord.transaction do
          transaction.reload
          subject = transaction.actor_ref
          refuse!("authorization_evidence_incomplete", "authorization evidence is incomplete") if subject.blank?

          reservation_writer.lock_subject!(subject)
          transaction.class.transaction do
            transaction.reload
            refuse!(
              "authorization_changed",
              "authorization transaction changed",
            ) unless transaction.actor_ref == subject

            finalize_authorization!(mode, payload, selected_session_refs, generation:)
          end
        end
      end
    end

    OpBaseAppRecord.connected_to(role: :writing) do
      resolution_model.transaction do
        subject = transaction.actor_ref
        resolution_model.lock_subject!(subject)
        transaction.reload
        refuse!(
          "authorization_changed",
          "authorization transaction changed",
        ) unless transaction.actor_ref == subject
        if mode != :initial && resolution_model.superseded?(transaction:, binding:)
          raise Superseded.new("resolution_superseded", "sign-in was replaced by a newer attempt")
        end

        finalize_authorization!(mode, payload, selected_session_refs, generation:)
      end
    end
  end

  def finalize_authorization!(mode, payload, selected_session_refs, generation:)
    outcome = nil
    transaction.finalize_base!(result_generation: generation) do |locked|
      locked_binding = binding_model.lock.find(binding.id)
      validate_result_binding!(locked, locked_binding)
      auth_session = ceremony_model.lock.find(locked_binding.admitted_auth_ceremony_session_id)
      if org? && mode != :initial && !pending_cutover?
        refuse!("resolution_realm_unsupported", "resolution is unavailable in this realm")
      end

      decision_time = locked.class.database_now
      validate_parent!(locked, decision_time)
      refuse!("admission_expired", "sign-in path curfew has passed") unless locked_binding.curfew_at > decision_time

      epoch = validate_auth_session!(locked, auth_session, decision_time)
      if mode == :initial
        validate_result_payload!(locked, generation, decision_time, payload)
        outcome = finish_initial!(locked, locked_binding, auth_session, decision_time, epoch)
      else
        if org?
          outcome = finish_org_resolution!(
            mode, locked, locked_binding, auth_session, decision_time, epoch,
            selected_session_refs,
          )
          next({ status: :success, browser_session_ref: outcome.root_token.public_id }) if outcome.is_a?(Result)

          next
        end
        resolution = find_pending_resolution!(locked, locked_binding, decision_time, epoch)
        outcome = finish_resolution!(
          mode, resolution, locked, auth_session, decision_time, epoch,
          selected_session_refs,
        )
      end
      { status: :success, browser_session_ref: outcome.root_token.public_id } if outcome.is_a?(Result)
    end
    outcome
  end

  def finish_initial!(locked, locked_binding, auth_session, now, epoch)
    if current_root && !(current_root.subject_public_id == locked.actor_ref)
      refuse!("browser_identity_changed", "Visa browser identity changed")
    end
    refuse_if_account_stopped!(locked, epoch:)
    return finish_org_initial!(locked, locked_binding, auth_session, now, epoch) if org?

    # Retain terminal children until their authorization is purged so transport reissue
    # cannot turn a cancelled or previously admitted result into a fresh sign-in.
    refuse!(
      "resolution_already_admitted",
      "resolution was already admitted",
    ) if resolution_model.exists?(transaction_id: locked.id)

    if pending_cutover? || !current_root
      sessions = active_sessions(locked, now)
      refuse!(
        "session_count_exceeds_maximum",
        "active session count exceeds the configured limit",
      ) if sessions.size > ClientToken::MAX_TOTAL_SESSIONS_PER_USER
    end

    replace_waiting_resolution!(locked, now)
    if sessions && sessions.size + pending_capacity_used(locked, now) >= session_limit
      return admit_resolution!(locked, locked_binding, now, sessions)
    end

    return reserve_result!(locked, locked_binding, auth_session, now) if pending_cutover?

    issue_result!(locked, auth_session, now, epoch)
  end

  def finish_org_initial!(locked, locked_binding, auth_session, now, epoch)
    unless pending_cutover?
      if !current_root && active_sessions(locked, now).size >= OperatorToken::MAX_SESSIONS_PER_STAFF
        refuse!("session_capacity_full", "session capacity is not available")
      end
      return issue_result!(locked, auth_session, now, epoch)
    end

    sessions = active_sessions(locked, now)
    pending_count = pending_capacity_used(locked, now)
    if sessions.size + pending_count >= session_limit
      return PendingResolution.new(sessions:, selections_required: sessions.size + pending_count - session_limit + 1)
    end

    reserve_result!(locked, locked_binding, auth_session, now)
  end

  def replace_waiting_resolution!(locked, now)
    previous = resolution_model.find_by(subject_public_id: locked.actor_ref, status: "pending")
    return unless previous

    if previous.expires_at <= now
      previous.update!(status: "expired")
    else
      previous.supersede!
    end
  end

  def active_sessions(locked, now)
    root_model.active_status(now).where(subject_public_id: locked.actor_ref, rotated_at: nil)
      .order(created_at: :desc, id: :desc).limit(ClientToken::MAX_TOTAL_SESSIONS_PER_USER + 1).to_a
  end

  def admit_resolution!(locked, locked_binding, now, sessions)
    resolution_model.create!(
      transaction_id: locked.id, admission_binding_id: locked_binding.id, subject_public_id: locked.actor_ref,
      result_generation: locked.result_generation, status: "pending",
      expires_at: [now + RESOLUTION_TTL, locked.expires_at, locked.login_challenge_expires_at,
                   locked_binding.curfew_at,].min,
    )
    PendingResolution.new(
      sessions:,
      selections_required: sessions.size + pending_capacity_used(
        locked,
        now,
      ) - session_limit + 1,
    )
  end

  def find_pending_resolution!(locked, locked_binding, now, epoch)
    # The pending resolution was admitted with no visible root. A SameSite=Strict root first seen on
    # the same-origin continuation is tolerated only when it belongs to this actor.
    if current_root && current_root.subject_public_id != locked.actor_ref
      refuse!("browser_identity_changed", "Visa browser identity changed")
    end
    refuse_if_account_stopped!(locked, epoch:)

    resolution = resolution_model.lock.find_by!(
      transaction_id: locked.id, admission_binding_id: locked_binding.id, subject_public_id: locked.actor_ref,
      result_generation: locked.result_generation, status: "pending",
    )
    refuse!("resolution_expired", "resolution expired") if resolution.expires_at <= now

    resolution
  end

  def refuse_if_account_stopped!(locked, epoch:)
    owner = org? ? OpBaseOrgRecord : OpBaseAppRecord
    stopped =
      owner.connected_to(role: :writing) do
        governance_revocation_receipt_after_authentication?(locked) ||
          authentication_epoch_below_stop_cutoff?(locked, epoch)
      end
    return unless stopped

    refuse!("authentication_precedes_account_stop", "authentication is older than the account stop")
  end

  def governance_revocation_receipt_after_authentication?(locked)
    command = { sub: governance_subject_ref(locked), scope: "all_sessions" }.to_json
    governance_revocation_receipt_model.where(committed_at: locked.authenticated_at..)
      .exists?(["command @> CAST(? AS jsonb)", command])
  end

  def governance_subject_ref(locked)
    prefix = org? ? "opr" : "cli"
    "#{prefix}_#{locked.actor_ref}"
  end

  def authentication_epoch_below_stop_cutoff?(locked, epoch)
    cutoff_epoch = authority_stop_epoch_cutoff_model.joins(:stop).where(
      authority_stop_model.table_name => {
        principal_public_id: locked.actor_ref,
        scope_id: OpAuthorityStopReference.scope_id("all_roots_of_principal"),
      },
    ).maximum(:cutoff_epoch)

    cutoff_epoch && epoch < cutoff_epoch
  end

  def governance_revocation_receipt_model
    org? ? OpOrgGovernanceRevocationReceipt : OpAppGovernanceRevocationReceipt
  end

  def authority_stop_model
    org? ? OpOrgAuthorityStop : OpAppAuthorityStop
  end

  def authority_stop_epoch_cutoff_model
    org? ? OpOrgAuthorityStopEpochCutoff : OpAppAuthorityStopEpochCutoff
  end

  def finish_resolution!(mode, resolution, locked, auth_session, now, epoch, selected_session_refs)
    if mode == :cancel
      resolution.update!(status: "cancelled")
      return :cancelled
    end

    sessions = active_sessions(locked, now)
    refuse!(
      "session_count_exceeds_maximum",
      "active session count exceeds the configured limit",
    ) if sessions.size > ClientToken::MAX_TOTAL_SESSIONS_PER_USER

    selections_required = [sessions.size + pending_capacity_used(locked, now) - session_limit + 1, 0].max
    return PendingResolution.new(sessions:, selections_required:) if mode == :preview
    return replace_visible_root!(resolution, locked, auth_session, epoch) if current_root && !pending_cutover?

    prior_roots =
      if selections_required.positive?
        stop_selected_sessions!(locked, sessions, selected_session_refs, selections_required)
      else
        []
      end
    decision_time = locked.class.database_now
    validate_parent!(locked, decision_time)
    refuse!("resolution_expired", "resolution expired") unless resolution.expires_at > decision_time
    refuse!("session_capacity_full", "session capacity is still full") if active_sessions(
      locked,
      decision_time,
    ).size >= session_limit
    refuse_if_account_stopped!(locked, epoch:)

    result =
      if pending_cutover?
        binding_row = binding_model.lock.find(resolution.admission_binding_id)
        reserve_result!(locked, binding_row, auth_session, decision_time, prior_roots:)
      else
        issue_result!(locked, auth_session, decision_time, epoch)
      end
    resolution.update!(status: "resolved")
    result
  end

  def finish_org_resolution!(mode, locked, binding_row, auth_session, now, epoch, selected_session_refs)
    refuse_if_account_stopped!(locked, epoch:)
    if mode == :cancel
      locked.cancel_for_replaced_resolution!
      return :cancelled
    end

    sessions = active_sessions(locked, now)
    selections_required = [sessions.size + pending_capacity_used(locked, now) - session_limit + 1, 0].max
    return PendingResolution.new(sessions:, selections_required:) if mode == :preview

    prior_roots =
      if selections_required.positive?
        stop_selected_sessions!(locked, sessions, selected_session_refs, selections_required)
      else
        []
      end
    now = locked.class.database_now
    validate_parent!(locked, now)
    reserve_result!(locked, binding_row, auth_session, now, prior_roots:)
  end

  # Replacing the browser's own root leaves the actor's session count unchanged, so the selection
  # made for a new session is not applied and no other session is stopped.
  def replace_visible_root!(resolution, locked, auth_session, epoch)
    decision_time = locked.class.database_now
    validate_parent!(locked, decision_time)
    refuse!("resolution_expired", "resolution expired") unless resolution.expires_at > decision_time
    refuse_if_account_stopped!(locked, epoch:)

    result = issue_result!(locked, auth_session, decision_time, epoch)
    resolution.update!(status: "resolved")
    result
  end

  def stop_selected_sessions!(locked, sessions, selected_refs, selections_required)
    unless selected_refs.is_a?(Array) && selected_refs.uniq.size == selections_required &&
        selected_refs.size == selections_required
      refuse!("session_selection_count_invalid", "choose exactly the required number of active sessions")
    end

    selected = sessions.select { |root| selected_refs.include?(root.public_id) }
    refuse!(
      "selected_session_unavailable",
      "selected session is unavailable",
    ) unless selected.size == selections_required

    selected.sort_by(&:device_session_id).each do |root|
      stop = OpAuthorityStopCommitter.stop_root(
        root:, cause: "revoke_others", principal_public_id: locked.actor_ref,
        authority_evidence_ref: "oidc-resolution:#{locked.transaction_id}", require_current: true,
      )
      refuse!(
        "selected_session_unavailable",
        "selected session is unavailable",
      ) unless stop.stopped? && !stop.replayed?
    end
    selected
  end

  def issue_result!(locked, auth_session, now, epoch)
    root, refresh_token = establish_root!(locked, auth_session, now, epoch)
    raw_code, code_expires_at = code_model.issue!(transaction: locked, root:, now:)
    access_token, access_expires_at = issue_root_access_token!(root, locked, now)
    Result.new(
      root_token: root, refresh_token:, access_token:, access_expires_at:,
      authorization_code: raw_code, code_expires_at:,
    )
  end

  def validate_request_profile!
    @transaction = transaction.class.includes(:par_context, :pkce_challenge).find(transaction.id)
    client = OidcClientRegistry.find(transaction.client_id)
    issuer = OidcIssuer.for_resource_type(resource_type)
    refuse!(
      "client_registration_mismatch",
      "authorization request no longer matches its client registration",
    ) unless
      valid_client?(client) && valid_request?(client, issuer)
  end

  def valid_client?(client)
    OidcClientRegistry.par_client?(client, resource_type:)
  end

  def valid_request?(client, issuer)
    transaction.surface == surface && transaction.response_type == "code" &&
      OidcClientRegistry.valid_redirect_uri?(
        client.client_id, transaction.redirect_uri, resource_type: resource_type,
      ) && valid_scopes?(client) && valid_par_context?(issuer) && valid_pkce?
  end

  def valid_scopes?(client)
    scopes = transaction.scope.to_s.split
    scopes.include?("openid") && (scopes - client.allowed_scopes).empty?
  end

  def valid_par_context?(issuer)
    context = transaction.par_context
    context && context.issuer == issuer && context.realm == surface &&
      (context.dpop_jkt == "" || context.dpop_jkt.to_s.match?(/\A[A-Za-z0-9_-]{43}\z/))
  end

  def valid_pkce?
    challenge = transaction.pkce_challenge
    challenge && challenge.code_challenge_method == "S256" &&
      challenge.code_challenge.to_s.match?(/\A[A-Za-z0-9_-]{43}\z/)
  end

  def validate_parent!(locked, decision_time)
    if locked.expired?(now: decision_time) || locked.login_challenge_expired?(now: decision_time)
      refuse!("authorization_expired", "authorization transaction is expired")
    end
    refuse!("authorization_not_pending", "authorization transaction is no longer pending") unless
      locked.authenticated? && !locked.base_finalized?
    refuse!("authorization_evidence_incomplete", "authorization evidence is incomplete") unless
      locked.actor_ref.present? && locked.authenticated_at.present?
    refuse!("authorization_changed", "authorization transaction changed") unless
      locked.id == transaction.id && locked.transaction_id == transaction.transaction_id
  end

  def validate_result_payload!(locked, generation, decision_time, payload)
    payload_matches = payload.fetch("purpose") == "authentication_result" &&
      payload.fetch("subject_ref") == locked.transaction_id &&
      payload.fetch("ceremony_session_ref") == locked.session_ref &&
      locked.result_delivery_matches?(
        result_digest: payload.fetch("result_digest"), result_generation: generation, now: decision_time,
      )
    refuse!("result_unavailable", "authorization result is unavailable") unless payload_matches
  end

  def validate_result_binding!(locked, current)
    binding_matches = current.authorization_transaction_id == locked.id && current.redeemed? &&
      current.purpose == "authentication_handoff" &&
      current.admitted_auth_ceremony_session_id.present? &&
      current.admitted_auth_ceremony_session_id == binding.admitted_auth_ceremony_session_id &&
      current.base_browser_digest == binding.base_browser_digest && current.base_token_id == binding.base_token_id
    refuse!("result_binding_changed", "authorization result binding changed") unless binding_matches
  end

  def validate_auth_session!(locked, auth_session, decision_time)
    subject, epoch = evidence_subject_and_epoch(auth_session)
    evidence_matches = auth_session.completed? &&
      auth_session.admission_purpose == "authentication_handoff" &&
      BaseAppFapiAuthenticationProfile.matches?(
        oidc_method: locked.auth_method, acr: locked.acr, ceremony_method: auth_session.authentication_method,
      ) &&
      subject == locked.actor_ref && epoch.is_a?(Integer) && epoch >= 0 &&
      auth_session.authentication_event_at == locked.authenticated_at &&
      auth_session.sid_digest == locked.session_ref && auth_session.authentication_event_at <= decision_time
    refuse!("authentication_evidence_changed", "authentication evidence changed") unless evidence_matches

    epoch
  end

  def establish_root!(locked, auth_session, decision_time, epoch)
    current_root ? replace_root!(current_root, auth_session, decision_time, epoch) :
      create_root!(locked, auth_session, decision_time, epoch)
  end

  def replace_root!(root, auth_session, decision_time, epoch)
    rotation = root_model.replace_current_for_reauthentication!(
      token: root,
      authentication_event_at: auth_session.authentication_event_at,
      established_authentication_method: auth_session.authentication_method,
      now: decision_time,
    )
    replacement = rotation.fetch(:token)
    replacement.update!(
      authentication_epoch: epoch,
      authentication_event_at: auth_session.authentication_event_at,
      established_authentication_method: auth_session.authentication_method,
    )
    [replacement, rotation.fetch(:refresh_token)]
  end

  def create_root!(locked, auth_session, decision_time, epoch)
    root = root_model.create!(
      subject_public_id: locked.actor_ref,
      authentication_epoch: epoch,
      authentication_event_at: auth_session.authentication_event_at,
      established_authentication_method: auth_session.authentication_method,
      root_login_established_at: decision_time,
      created_at: decision_time,
    )
    refresh_token, verifier = root_model.generate_refresh_token(public_id: root.public_id)
    root.update!(refresh_token_digest: root_model.digest_refresh_token(verifier))
    [root, refresh_token]
  end

  def issue_root_access_token!(root, transaction, decision_time)
    expires_at = [
      decision_time + SecurityTokenLifetimes::AUTH_ACCESS_JWT_TTL, root.discard_at,
    ].min
    token = SecurityJwtAuthAccessTokenCodec.encode(
      nil,
      host: OidcIssuer.host_for_resource_type(resource_type),
      resource_type: resource_type,
      subject: root.subject_public_id,
      session_public_id: root.device_session_record.public_id,
      oidc_jti: root.oidc_jti,
      expires_at: expires_at,
      acr: transaction.acr,
      amr: [root.established_authentication_method],
      auth_time: transaction.authenticated_at,
      authentication_context: root.strict_authentication_context_value.to_s,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
    )
    refuse!("browser_token_issuance_failed", "Visa browser authority token could not be issued") if token.blank?

    [token, expires_at]
  end
end
