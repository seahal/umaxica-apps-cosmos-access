# typed: false
# frozen_string_literal: true

# == Schema Information
#
# Table name: client_sign_up_flows
# Database name: op_base_app
#
#  id                              :bigint           not null, primary key
#  cancelled_at                    :datetime
#  checkpoint_version              :integer          default(0), not null
#  cleanup_attempted_at            :datetime
#  cleanup_attempts_count          :integer          default(0), not null
#  cleanup_completed_at            :datetime
#  cleanup_error_code              :string
#  completed_at                    :datetime
#  completed_requirements          :jsonb            not null
#  discard_at                    :datetime         default(Infinity), not null
#  entry_method                    :string           not null
#  expires_at                      :datetime         not null
#  failed_at                       :datetime
#  issued_at                       :datetime         not null
#  nonce_digest                    :string           not null
#  pending_contact_type            :string
#  purge_eligible_at                       :datetime         default(Infinity), not null
#  return_to                       :text
#  social_provider                 :string
#  state                           :string           not null
#  step                            :string           not null
#  created_at                      :datetime         not null
#  updated_at                      :datetime         not null
#  cleanup_status_id               :bigint           default(10), not null
#  pending_contact_id              :bigint
#  pending_passkey_registration_id :bigint
#  principal_id                    :bigint
#  public_id                       :string(21)       not null
#  status_id                       :bigint           default(10), not null
#  token_id                        :bigint
#
# Indexes
#
#  index_client_sign_up_flows_on_cleanup_status_id_and_purge_eligible_at  (cleanup_status_id,purge_eligible_at)
#  index_client_sign_up_flows_on_discard_at                     (discard_at)
#  index_client_sign_up_flows_on_expires_at                       (expires_at)
#  index_client_sign_up_flows_on_pending_contact_id               (pending_contact_id)
#  index_client_sign_up_flows_on_pending_passkey_registration_id  (pending_passkey_registration_id)
#  index_client_sign_up_flows_on_principal_id                     (principal_id)
#  index_client_sign_up_flows_on_public_id                        (public_id) UNIQUE
#  index_client_sign_up_flows_on_state                            (state)
#  index_client_sign_up_flows_on_status_id_and_expires_at         (status_id,expires_at)
#  index_client_sign_up_flows_on_token_id                         (token_id)
#
# Foreign Keys
#
#  fk_rails_...  (cleanup_status_id => client_sign_up_flow_cleanup_statuses.id)
#  fk_rails_...  (status_id => client_sign_up_flow_statuses.id) ON DELETE => restrict
#  fk_rails_...  (token_id => client_tokens.id) ON DELETE => restrict
#
class ClientSignUpFlow < OpBaseAppRecord
  include SignFlow

  before_validation :generate_public_id, on: :create
  before_validation :refresh_generated_public_id_after_collision, on: :create
  before_validation :normalize_completed_requirements
  before_validation :default_cleanup_status
  before_validation :cap_expiry_at_admission_curfew, on: :create
  before_validation :assign_default_status_id
  before_validation :sync_legacy_state_from_status
  before_create :generate_public_id
  around_create :retry_public_id_collision
  validate :public_id_immutable_after_create, on: :update

  validates :public_id, presence: true, length: { is: PublicId::GENERATION_SIZE }, uniqueness: true
  attribute :discard_at, :datetime, default: -> { Retainable::SENTINEL }
  attribute :purge_eligible_at, :datetime, default: -> { Retainable::SENTINEL }

  validates :discard_at, presence: true
  validates :purge_eligible_at, presence: true
  validate :retention_order_valid
  validate :retention_times_not_before_created_at, on: :update

  Retainable.registry << self unless Retainable.registry.include?(self)
  attribute :issued_at, :datetime, default: -> { Time.current }
  attribute :expires_at, :datetime, default: -> { default_ttl.from_now }

  validates :nonce_digest, presence: true
  validates :issued_at, :expires_at, presence: true
  validate :expires_after_issued_at

  scope :recent_first, -> { order(created_at: :desc) }
  scope :current,
        -> do
          where(arel_table[:discard_at].gt(Time.current))
            .where(arel_table[:expires_at].gt(Time.current))
        end
  include FlowSignUp

  include SignUpFlowTicket

  validates :entry_method, presence: true, inclusion: { in: ->(record) { record.class::ENTRY_METHODS } }
  validates :pending_contact_type, inclusion: { in: SignUpFlowTicket::CONTACT_TYPES }, allow_nil: true
  validates :completed_requirements, exclusion: { in: [nil] }
  validate :completed_requirements_is_object
  validate :return_to_is_safe_internal_path
  validate :completed_requirements_exclude_secret_credential_material

  cycle_status_column :status_id

  STATUS_MODEL = ClientSignUpFlowStatus
  ENTRY_METHODS = %w(email telephone google apple).freeze
  SOCIAL_ENTRY_METHODS = %w(google apple).freeze
  TERMINAL_RETENTION_PERIOD = 30.minutes
  STATUSES = {
    "STARTED" => STATUS_MODEL::STARTED,
    "CONTACT_PENDING" => STATUS_MODEL::CONTACT_PENDING,
    "CREDENTIAL_PENDING" => STATUS_MODEL::CREDENTIAL_PENDING,
    "CONTACT_VERIFIED" => STATUS_MODEL::CONTACT_VERIFIED,
    "SOCIAL_CALLBACK_PENDING" => STATUS_MODEL::SOCIAL_CALLBACK_PENDING,
    "GUARDRAIL_PENDING" => STATUS_MODEL::GUARDRAIL_PENDING,
    "CHECKPOINT_PENDING" => STATUS_MODEL::CHECKPOINT_PENDING,
    "FINALIZING" => STATUS_MODEL::FINALIZING,
    "COMPLETED" => STATUS_MODEL::COMPLETED,
    "FAILED" => STATUS_MODEL::FAILED,
    "EXPIRED" => STATUS_MODEL::EXPIRED,
    "CANCELLED" => STATUS_MODEL::CANCELLED,
    "HALTED" => STATUS_MODEL::HALTED,
  }.freeze
  HISTORICAL_STATUSES = {
    "FINALIZED" => STATUS_MODEL::FINALIZED,
    "SIGN_IN_HANDOFF_PENDING" => STATUS_MODEL::SIGN_IN_HANDOFF_PENDING,
  }.freeze
  STATUS_NAMES = STATUSES.merge(HISTORICAL_STATUSES).invert.freeze
  STATUS_IDS = (STATUSES.values + HISTORICAL_STATUSES.values).freeze
  STEPS = %w(start contact credential contact_verified social_callback guardrail checkpoint finalizing completed failed
             expired cancelled halted).freeze
  TRANSITIONS = {
    STATUS_MODEL::STARTED => [
      STATUS_MODEL::CONTACT_PENDING,
      STATUS_MODEL::CREDENTIAL_PENDING,
      STATUS_MODEL::SOCIAL_CALLBACK_PENDING,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::CONTACT_PENDING => [
      STATUS_MODEL::CREDENTIAL_PENDING,
      STATUS_MODEL::CONTACT_VERIFIED,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::CREDENTIAL_PENDING => [
      STATUS_MODEL::CONTACT_VERIFIED,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::CONTACT_VERIFIED => [
      STATUS_MODEL::GUARDRAIL_PENDING,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::SOCIAL_CALLBACK_PENDING => [
      STATUS_MODEL::CONTACT_VERIFIED,
      STATUS_MODEL::GUARDRAIL_PENDING,
      STATUS_MODEL::CHECKPOINT_PENDING,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::GUARDRAIL_PENDING => [
      STATUS_MODEL::CHECKPOINT_PENDING,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::CHECKPOINT_PENDING => [
      STATUS_MODEL::FINALIZING,
      STATUS_MODEL::EXPIRED,
      STATUS_MODEL::CANCELLED,
      STATUS_MODEL::HALTED,
    ],
    STATUS_MODEL::FINALIZING => [STATUS_MODEL::COMPLETED, STATUS_MODEL::EXPIRED, STATUS_MODEL::CANCELLED, STATUS_MODEL::HALTED],
    STATUS_MODEL::COMPLETED => [],
    STATUS_MODEL::FAILED => [],
    STATUS_MODEL::EXPIRED => [],
    STATUS_MODEL::CANCELLED => [],
    STATUS_MODEL::HALTED => [],
  }.freeze

  # A sign-up flow starts before a root token exists and keeps its own lifecycle if no token is issued.
  belongs_to :token, class_name: "ClientToken", optional: true
  belongs_to :auth_admission_binding, class_name: "ClientAuthAdmissionBinding", optional: false
  attr_readonly :auth_admission_binding_id
  belongs_to :status, class_name: "ClientSignUpFlowStatus"
  belongs_to :cleanup_status, class_name: "ClientSignUpFlowCleanupStatus", optional: false

  validates :status_id, inclusion: { in: ->(record) { record.class::STATUS_IDS } }
  validates :step, presence: true, inclusion: { in: STEPS }
  validates :state, presence: true
  validates :auth_admission_binding_id,
            uniqueness: { conditions: -> { where(status_id: ClientSignUpFlow.sign_up_in_progress_status_ids) } },
            if: :sign_up_in_progress?
  validate :legacy_state_matches_status
  validate :step_matches_status
  validate :completed_status_has_completed_at
  validate :sign_up_admission_is_redeemed, on: :create

  validates :social_provider, inclusion: { in: SOCIAL_ENTRY_METHODS }, allow_nil: true
  validates :result_digest, length: { maximum: 64 }, uniqueness: true, allow_nil: true

  def self.cleanup_status_class
    ClientSignUpFlowCleanupStatus
  end

  public

  def advance_auth_registration_to_requirements!
    transition_sign_up_to!("GUARDRAIL_PENDING")
  end

  def complete_auth_registration!
    with_cycle_lock do
      transition_sign_up_to!("CHECKPOINT_PENDING")
      begin_sign_up_finalization!
      complete_sign_up!
    end
  end

  def renew_auth_contact_phase!
    with_cycle_lock do
      now = self.class.database_now
      unless sign_up_contact_pending? && expires_at > now && cycle_accessible?(now)
        raise FlowInvalidTransition, "Auth registration contact phase is unavailable"
      end

      update!(checkpoint_version: checkpoint_version + 1)
    end
  end

  def cancel_sign_up!
    with_terminal_artifact_cleanup { super }
  end

  def halt_sign_up!
    with_terminal_artifact_cleanup { super }
  end

  def expire_sign_up!
    with_terminal_artifact_cleanup { super }
  end

  def registration_completion
    raise GovernanceLookupUnavailableError, "Governance registration completion lookup is unavailable"
  end

  def lock_registration_parent!
    raise GovernanceLookupUnavailableError, "Governance registration authority is unavailable"
  end

  def require_registration_authority!
    raise GovernanceLookupUnavailableError, "Governance registration authority is unavailable"
  end

  private

  def transition_sign_up_to!(next_status_name, changes: {}, timestamp_fields: [])
    auth_registration_transition = ENTRY_METHODS.include?(entry_method) &&
      next_status_name.in?(
        %w(CONTACT_PENDING CONTACT_VERIFIED CREDENTIAL_PENDING SOCIAL_CALLBACK_PENDING GUARDRAIL_PENDING
           CHECKPOINT_PENDING FINALIZING COMPLETED),
      )
    unless %w(EXPIRED CANCELLED HALTED).include?(next_status_name) || auth_registration_transition
      raise GovernanceLookupUnavailableError, "Governance sign-up authority is unavailable"
    end

    super
  end

  # Terminal cleanup is local to Access. Governance independently expires unacknowledged
  # registration claims; their absence is not inferred from an Access-side lookup.
  def cycle_transition_attributes(next_status_id, now, changes, timestamp_fields: [])
    attributes = super.merge(checkpoint_version: checkpoint_version + 1)
    return attributes unless self.class.sign_up_terminal_status_ids.include?(next_status_id)

    retention = {
      discard_at: [created_at, now].compact.max,
      purge_eligible_at: now + TERMINAL_RETENTION_PERIOD,
    }
    return attributes.merge(retention) if next_status_id == cycle_status_id_for("COMPLETED")

    attributes.merge(
      retention,
      cleanup_status_id: cleanup_status_id_for(:completed),
      cleanup_completed_at: now,
      cleanup_error_code: nil,
    )
  end

  def with_terminal_artifact_cleanup
    with_cycle_lock do
      expire_local_sign_up_otp_challenges!
      expire_local_social_candidates!
      yield
    end
  end

  def expire_local_sign_up_otp_challenges!
    binding = ClientAuthAdmissionBinding.lock.find(auth_admission_binding_id)
    ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
    transaction = ClientOidcAuthorizationTransaction.find(binding.authorization_transaction_id)
    scope = {
      surface: "app",
      actor_ref: transaction.transaction_id,
      session_ref: ceremony.sid_digest,
      operation: "sign_up",
    }

    ClientEmailCeremonyTransaction.where(scope).order(:id).each(&:cancel_email_otp!)
    ClientTelephoneCeremonyTransaction.where(scope).order(:id).each(&:cancel_telephone_otp!)
  end

  def expire_local_social_candidates!
    binding = ClientAuthAdmissionBinding.find(auth_admission_binding_id)
    ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
    transaction = ClientOidcAuthorizationTransaction.find(binding.authorization_transaction_id)
    IdentitySocialCeremonyCandidate.where(
      surface: "app", actor_ref: ceremony.sid_digest, session_ref: ceremony.sid_digest,
      transaction_id: transaction.transaction_id, operation: "signup", consumed_at: nil,
    ).order(:id).each(&:expire!)
  end
  public_class_method :cleanup_status_class
end
