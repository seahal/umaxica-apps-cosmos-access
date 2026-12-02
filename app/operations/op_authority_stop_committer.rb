# typed: false
# frozen_string_literal: true

# The one OP authority-stop primitive (BX-1, D-119; two.md 5.8 v2, D-172, D-173).
#
# Every revocation of an OP root or grant goes through here. In one transaction of the realm OP
# database (joined when the caller already holds one) it records the stop with its cause, scope and
# principal, revokes the targets under the Device Session -> root -> grant lock order that every
# issuance path takes, and writes the target rows, an epoch cutoff child for principal-wide stops,
# one durable Back-Channel Logout participant row per revoked grant (D-117). After the commit the
# outbox job is enqueued (D-121).
#
# A re-run with the same idempotency key returns the stored stop and revokes or notifies nothing
# again (D-123). A legacy-revoked root with live grants is repaired by recording those grant stops
# and durable participants together with the root target.
class OpAuthorityStopCommitter
  class Refused < StandardError; end

  Result =
    Data.define(:stop, :replayed) do
      def replayed? = replayed

      def stopped? = !stop.nil?
    end

  REALMS = {
    "app" => {
      stop: OpAppAuthorityStop,
      public_id_constraint: "index_op_app_authority_stops_on_public_id",
      root_target: OpAppAuthorityStopRootTarget,
      grant_target: OpAppAuthorityStopGrantTarget,
      epoch_cutoff: OpAppAuthorityStopEpochCutoff,
      participant: OpAppAuthorityStopParticipant,
      root: ClientToken,
      grant: OpAppGrant,
      device: ClientDeviceSession,
      device_session_association: :client_device_session,
      root_key: :client_token_id,
      resource_type: "client",
    },
    "org" => {
      stop: OpOrgAuthorityStop,
      public_id_constraint: "index_op_org_authority_stops_on_public_id",
      root_target: OpOrgAuthorityStopRootTarget,
      grant_target: OpOrgAuthorityStopGrantTarget,
      epoch_cutoff: OpOrgAuthorityStopEpochCutoff,
      participant: OpOrgAuthorityStopParticipant,
      root: OperatorToken,
      grant: OpOrgGrant,
      device: OperatorDeviceSession,
      device_session_association: :operator_device_session,
      root_key: :operator_token_id,
      resource_type: "operator",
    },
  }.freeze
  BROWSER_CAUSES = %w(browser_logout rp_initiated_logout).freeze
  CAUSE_SCOPES = {
    "browser_logout" => %w(root).freeze,
    "rp_initiated_logout" => %w(root).freeze,
    "token_revocation" => %w(grant).freeze,
    "refresh_reuse" => %w(grant).freeze,
    "revoke_others" => %w(root).freeze,
    "credential_change" => %w(root).freeze,
    "identity_stop" => %w(all_roots_of_principal).freeze,
    "administrative" => %w(root all_roots_of_principal).freeze,
    "risk" => %w(root all_roots_of_principal).freeze,
  }.freeze
  # BX-10: a participant is retried until the grant's absolute expiry plus the longest browser
  # access JWT lifetime and clock skew.
  DELIVERY_GRACE = SecurityTokenLifetimes::BROWSER_ACCESS_JWT_TTL + 30.seconds

  class << self
    public

    # A single root. RP-initiated logout stops only its grants.
    def stop_root(root:, cause:, principal_public_id:, authority_evidence_ref:, require_current: false)
      idempotency_namespace = require_current ? "resolution-root" : "root"
      new(
        realm: realm_for_root(root), cause:, scope: "root", principal_public_id:, authority_evidence_ref:,
        roots: [root], idempotency_key: "#{idempotency_namespace}:#{root.public_id}", require_current:,
      ).call
    end

    # A Base expiry receipt can terminate only the root created by its activation.
    def stop_expired_base_activation(root:, principal_public_id:, authority_evidence_ref:)
      new(
        realm: realm_for_root(root), cause: "revoke_others", scope: "root", principal_public_id:,
        authority_evidence_ref:, roots: [root], idempotency_key: "base-sign-in-expired:#{root.public_id}",
        exact_root: true,
      ).call
    end

    # One grant (refresh family) only; its root is kept (`grant` scope).
    def stop_grant(grant:, cause:, principal_public_id:, authority_evidence_ref:)
      new(
        realm: realm_for_grant(grant), cause:, scope: "grant", principal_public_id:, authority_evidence_ref:,
        grant:, idempotency_key: "grant:#{grant.public_id}",
      ).call
    end

    # Every listed root of one principal, with the epoch cutoff that ended them
    # (`all_roots_of_principal` scope). Zero roots is a valid, recorded stop.
    def stop_principal(realm:, roots:, cause:, principal_public_id:, authority_evidence_ref:, cutoff_epoch:)
      new(
        realm:, cause:, scope: "all_roots_of_principal", principal_public_id:, authority_evidence_ref:,
        roots:, cutoff_epoch:, idempotency_key: "principal:#{principal_public_id}:#{authority_evidence_ref}",
      ).call
    end

    def realm_for_root(root)
      { ClientToken => "app", OperatorToken => "org" }.fetch(root.class)
    end

    def realm_for_grant(grant)
      { OpAppGrant => "app", OpOrgGrant => "org" }.fetch(grant.class)
    end

    def stop_class(realm) = REALMS.fetch(realm.to_s).fetch(:stop)

    private :new
  end

  def initialize(realm:, cause:, scope:, principal_public_id:, authority_evidence_ref:, idempotency_key:,
                 roots: [], grant: nil, cutoff_epoch: nil, require_current: false, exact_root: false)
    @realm = realm.to_s
    @config = REALMS.fetch(@realm)
    @cause = cause.to_s
    @scope = scope.to_s
    @principal_public_id = principal_public_id.to_s
    @authority_evidence_ref = authority_evidence_ref.to_s
    @idempotency_digest = Digest::SHA256.digest("#{@realm}:#{idempotency_key}")
    @roots = Array(roots)
    @grant = grant
    @cutoff_epoch = cutoff_epoch
    @require_current = require_current
    @exact_root = exact_root
    validate!
  end

  public

  def call
    result = nil
    stop_class.superclass.connected_to(role: :writing) do
      stop_class.transaction do
        lock_idempotency_key
        existing = stop_class.lock.find_by(realm:, idempotency_digest:)
        result =
          if existing
            Result.new(stop: existing, replayed: true)
          else
            commit_stop
          end
      end
    end
    schedule_delivery(result)
    result
  end

  private

  attr_reader :realm, :config, :cause, :scope, :principal_public_id, :authority_evidence_ref, :idempotency_digest,
              :roots, :grant, :cutoff_epoch

  def validate!
    validate_cause_and_scope!
    validate_authority_evidence!
    validate_scope_arguments!
    validate_target_realms!
  end

  def validate_cause_and_scope!
    OpAuthorityStopReference.cause_id(cause)
    OpAuthorityStopReference.scope_id(scope)
    allowed_scopes = CAUSE_SCOPES.fetch(cause)
    return if allowed_scopes.include?(scope)

    raise ArgumentError, "cause #{cause.inspect} requires one of scopes #{allowed_scopes.inspect}"
  end

  def validate_authority_evidence!
    # D-123: a stop without an established principal is refused.
    raise Refused, "authority stop requires an established principal" if principal_public_id.blank?
    raise Refused, "authority stop requires authority evidence" if authority_evidence_ref.blank?
    raise Refused, "authority evidence exceeds 128 characters" if authority_evidence_ref.length > 128
  end

  def validate_scope_arguments!
    case scope
    when "root"
      raise ArgumentError, "a root stop names exactly one root" unless roots.one? && grant.nil?
    when "grant"
      raise ArgumentError, "a grant stop names exactly one grant" unless grant && roots.empty?
    when "all_roots_of_principal"
      raise ArgumentError, "a principal stop needs its epoch cutoff" unless cutoff_epoch.is_a?(Integer)
      raise ArgumentError, "a principal stop names no grant" if grant
    end
    if scope != "all_roots_of_principal" && !cutoff_epoch.nil?
      raise ArgumentError, "only a principal stop carries an epoch cutoff"
    end
    return unless scope == "all_roots_of_principal" && cutoff_epoch < 1

    raise ArgumentError, "a principal stop cutoff must be positive"

  end

  def validate_target_realms!
    roots.each do |root|
      raise ArgumentError,
            "root #{root.class} does not belong to realm #{realm}" unless root.class == config.fetch(:root)
    end
    return unless grant && grant.class != config.fetch(:grant)

    raise ArgumentError, "grant #{grant.class} does not belong to realm #{realm}"

  end

  def lock_idempotency_key
    high, low = idempotency_digest.unpack("l>l>")
    stop_class.connection_pool.with_connection do |connection|
      connection.execute("DO $$ BEGIN PERFORM pg_advisory_xact_lock(#{high}, #{low}); END $$")
    end
  end

  def commit_stop
    now = stop_class.database_now
    targets = revoke_targets(now)
    return Result.new(stop: nil, replayed: false) unless targets

    revoked_roots, revoked_grants = targets
    if scope == "root" && revoked_roots.empty?
      return Result.new(stop: nil, replayed: false)
    end

    persist_stop!(now:, revoked_roots:, revoked_grants:)
  end

  def revoke_targets(now)
    (scope == "grant") ? revoke_grant_target(now) : revoke_root_targets(now)
  end

  def revoke_grant_target(now)
    locked = lock_grant_chain(grant)
    return unless locked

    locked.revoke_under_stop_lock!(status: grant_status, now:)
    [[], [locked]]
  end

  def revoke_root_targets(now)
    revoked_roots = []
    revoked_grants = []
    roots.sort_by(&:id).each do |root|
      locked_root, grants = lock_root_chain(root, now)
      next unless locked_root

      grants.each { |live| live.revoke_under_stop_lock!(status: grant_status, now:) }
      locked_root.revoke!(now:) unless locked_root.revoked?
      revoked_roots << locked_root
      revoked_grants.concat(grants)
    end
    [revoked_roots, revoked_grants]
  end

  def persist_stop!(now:, revoked_roots:, revoked_grants:)
    stop = create_stop_record!(now: now)
    revoked_roots.each { |root| model(:RootTarget).create!(stop:, root:) }
    revoked_grants.each { |live| model(:GrantTarget).create!(stop:, grant: live) }
    model(:EpochCutoff).create!(stop:, cutoff_epoch:) if scope == "all_roots_of_principal"
    revoked_grants.each { |live| record_participant!(stop, live, now) }
    Result.new(stop:, replayed: false)
  end

  def create_stop_record!(now:)
    retries = 0
    begin
      stop_class.transaction(requires_new: true) do
        stop_class.create!(
          public_id: PublicId.generate, realm:, cause_id: OpAuthorityStopReference.cause_id(cause),
          scope_id: OpAuthorityStopReference.scope_id(scope), principal_public_id:,
          authority_evidence_ref:, idempotency_digest:, occurred_at: now,
        )
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      raise unless generated_public_id_collision?(e)

      retries += 1
      raise if retries > PublicId::MAX_COLLISION_RETRIES

      retry
    end
  end

  def generated_public_id_collision?(error)
    case error
    when ActiveRecord::RecordInvalid
      errors = error.record.errors
      error.record.class == stop_class && errors.attribute_names == [:public_id] &&
        errors.details.fetch(:public_id).all? { |detail| detail.fetch(:error) == :taken }
    when ActiveRecord::RecordNotUnique
      native_error = error.cause
      return false unless native_error.is_a?(PG::UniqueViolation) && native_error.result

      native_error.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME) == config.fetch(:public_id_constraint)
    else
      false
    end
  end

  # Device Session -> root -> grants (id order); the order of RpSession#with_parent_and_self_lock.
  def lock_root_chain(root, now)
    device = config.fetch(:device).lock.find(root.device_session_id)
    locked_root = config.fetch(:root).lock.find(root.id)
    validate_exact_root_subject!(device, locked_root) if @exact_root
    return [nil, []] if @require_current && !current_root?(device, locked_root, now)

    scope_rows = live_grants_for_root(locked_root)
    grants = scope_rows.order(:id).lock.to_a
    ActiveRecord::Associations::Preloader.new(
      records: grants,
      associations: config.fetch(:device_session_association),
    ).call if grants.any?
    return [nil, []] if locked_root.revoked? && grants.empty? && !@exact_root

    [locked_root, grants]
  end

  def validate_exact_root_subject!(device, root)
    return if device.subject_public_id == principal_public_id && root.subject_public_id == principal_public_id

    raise Refused, "activation expiry root subject changed"
  end

  def current_root?(device, root, now)
    device.usable? && device.current_refresh_token_id == root.id &&
      device.subject_public_id == principal_public_id && root.subject_public_id == principal_public_id &&
      root.active_status?(now) && root.rotated_at.nil?
  end

  def live_grants_for_root(root)
    live = config.fetch(:grant).where(revoked_at: nil)
    matches = live.where(config.fetch(:root_key) => root.id)
    return matches if !root.device_session_id || @exact_root || cause == "rp_initiated_logout"

    matches.or(live.where(device_session_id: root.device_session_id))
  end

  def lock_grant_chain(target)
    device = config.fetch(:device).lock.find(target.device_session_id)
    root = config.fetch(:root).where(device_session_id: device.id).lock.find_by(id: device.current_refresh_token_id)
    raise ActiveRecord::RecordNotFound, "authority-stop grant has no current root" unless root

    locked = config.fetch(:grant).lock.find(target.id)
    raise Refused, "authority-stop grant device changed" unless locked.device_session_id == device.id

    locked.revoked_at.nil? ? locked : nil
  end

  def record_participant!(stop, live, now)
    endpoint_identity = OidcClientStoresStaticClientStore.backchannel_logout_uri_if_registered(live.oidc_client_id)
    return unless endpoint_identity

    deadline = [live.refresh_token_expires_at, now].compact.max + DELIVERY_GRACE
    model(:Participant).create!(
      stop:, grant: live, status_id: OpAuthorityStopReference.participant_status_id("pending"),
      issuer: OidcIssuer.for_resource_type(config.fetch(:resource_type)), client_id: live.oidc_client_id,
      sid: live.public_id, endpoint_identity:, next_attempt_at: now, deadline_at: deadline,
      lease_expires_at: now, last_outcome: "none",
    )
  end

  def grant_status
    BROWSER_CAUSES.include?(cause) ? "success" : "failed"
  end

  def schedule_delivery(result)
    return unless result.stopped? && !result.replayed?

    # Enqueued after the outermost commit; the recurring sweep covers a lost enqueue (D-121).
    ActiveRecord.after_all_transactions_commit do
      enqueued = OpOutboxDispatchJob.perform_later
      next unless enqueued == false

      Rails.logger.warn(
        JitLogEvent.format("oidc.backchannel_logout.enqueue", realm: result.stop.realm, outcome: "unavailable"),
      )
    end
  end

  def stop_class = config.fetch(:stop)

  def model(suffix)
    case suffix
    when :RootTarget then config.fetch(:root_target)
    when :GrantTarget then config.fetch(:grant_target)
    when :EpochCutoff then config.fetch(:epoch_cutoff)
    when :Participant then config.fetch(:participant)
    else raise ArgumentError, "unsupported authority-stop child #{suffix.inspect}"
    end
  end
end
