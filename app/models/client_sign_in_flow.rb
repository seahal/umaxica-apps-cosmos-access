# typed: false
# frozen_string_literal: true

# == Schema Information
#
# Table name: client_sign_in_flows
# Database name: op_base_app
#
#  id                    :bigint           not null, primary key
#  completed_at          :datetime
#  discard_at          :datetime         default(Infinity), not null
#  expires_at            :datetime         not null
#  issued_at             :datetime         not null
#  nonce_digest          :string           not null
#  purge_eligible_at             :datetime         default(Infinity), not null
#  return_to             :text
#  selector_completed_at :datetime
#  session_issued_at     :datetime
#  state_id              :bigint           default(10), not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  principal_id          :bigint
#  public_id             :string(21)       not null
#  selected_persona_id   :bigint
#  selected_region_id    :bigint
#  token_id              :bigint
#
# Indexes
#
#  index_client_sign_in_flows_on_discard_at         (discard_at)
#  index_client_sign_in_flows_on_expires_at           (expires_at)
#  index_client_sign_in_flows_on_principal_id         (principal_id)
#  index_client_sign_in_flows_on_public_id            (public_id) UNIQUE
#  index_client_sign_in_flows_on_selected_persona_id  (selected_persona_id)
#  index_client_sign_in_flows_on_selected_region_id   (selected_region_id)
#  index_client_sign_in_flows_on_state_id             (state_id)
#  index_client_sign_in_flows_on_token_id             (token_id)
#
# Foreign Keys
#
#  fk_rails_...  (state_id => client_sign_in_flow_states.id)
#  fk_rails_...  (token_id => client_tokens.id) ON DELETE => cascade
#
class ClientSignInFlow < OpBaseAppRecord
  has_one :oidc_authorization_transaction,
          class_name: "ClientOidcAuthorizationTransaction",
          foreign_key: :secret_sign_in_flow_id,
          inverse_of: :secret_sign_in_flow,
          strict_loading: false,
          dependent: :restrict_with_exception
  has_many :secret_sign_in_receipts, class_name: "ClientSecretSignInReceipt", foreign_key: :sign_in_flow_id,
                                     inverse_of: false, dependent: :restrict_with_error
  has_many :session_limit_resolution_transactions,
           class_name: "ClientSessionLimitResolutionTransaction",
           foreign_key: :sign_in_flow_id,
           inverse_of: :sign_in_flow,
           dependent: :restrict_with_error
  include SignInFlow

  before_validation :generate_public_id, on: :create
  before_validation :refresh_generated_public_id_after_collision, on: :create
  before_validation :assign_default_state_id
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
  include FlowSignIn

  cycle_status_column :state_id

  STATE_MODEL = ClientSignInFlowState
  STATES = {
    "PRIMARY_PENDING" => STATE_MODEL::PRIMARY_PENDING,
    "MFA_PENDING" => STATE_MODEL::MFA_PENDING,
    "ELIGIBILITY_PENDING" => STATE_MODEL::ELIGIBILITY_PENDING,
    "SESSION_ISSUANCE_PENDING" => STATE_MODEL::SESSION_ISSUANCE_PENDING,
    "REQUIREMENTS_PENDING" => STATE_MODEL::REQUIREMENTS_PENDING,
    "SELECTOR_PENDING" => STATE_MODEL::SELECTOR_PENDING,
    "COMPLETED" => STATE_MODEL::COMPLETED,
    "FAILED" => STATE_MODEL::FAILED,
    "EXPIRED" => STATE_MODEL::EXPIRED,
    "CANCELLED" => STATE_MODEL::CANCELLED,
    "HALTED" => STATE_MODEL::HALTED,
  }.freeze
  HISTORICAL_STATES = {
    "SESSION_LIMIT_PENDING" => STATE_MODEL::SESSION_LIMIT_PENDING,
    "DASHBOARD_PENDING" => STATE_MODEL::DASHBOARD_PENDING,
    "RETURN_PENDING" => STATE_MODEL::RETURN_PENDING,
  }.freeze
  STATE_NAMES = STATES.merge(HISTORICAL_STATES).invert.freeze
  STATE_IDS = (STATES.values + HISTORICAL_STATES.values).freeze
  AUTH_ACTIVE_STATE_IDS = [10, 20, 40, 50, 60, 65].freeze
  TRANSITIONS = {
    STATE_MODEL::PRIMARY_PENDING => [
      STATE_MODEL::MFA_PENDING,
      STATE_MODEL::ELIGIBILITY_PENDING,
      STATE_MODEL::COMPLETED,
      STATE_MODEL::EXPIRED, STATE_MODEL::CANCELLED, STATE_MODEL::HALTED,
    ],
    STATE_MODEL::MFA_PENDING => [
      STATE_MODEL::ELIGIBILITY_PENDING,
      STATE_MODEL::EXPIRED, STATE_MODEL::CANCELLED, STATE_MODEL::HALTED,
    ],
    STATE_MODEL::ELIGIBILITY_PENDING => [STATE_MODEL::REQUIREMENTS_PENDING, STATE_MODEL::EXPIRED,
                                         STATE_MODEL::CANCELLED, STATE_MODEL::HALTED,],
    STATE_MODEL::REQUIREMENTS_PENDING => [STATE_MODEL::SELECTOR_PENDING, STATE_MODEL::EXPIRED, STATE_MODEL::CANCELLED, STATE_MODEL::HALTED],
    STATE_MODEL::SELECTOR_PENDING => [STATE_MODEL::SESSION_ISSUANCE_PENDING, STATE_MODEL::EXPIRED,
                                      STATE_MODEL::CANCELLED, STATE_MODEL::HALTED,],
    STATE_MODEL::SESSION_ISSUANCE_PENDING => [STATE_MODEL::COMPLETED, STATE_MODEL::EXPIRED, STATE_MODEL::CANCELLED, STATE_MODEL::HALTED],
    STATE_MODEL::COMPLETED => [],
    STATE_MODEL::FAILED => [],
    STATE_MODEL::EXPIRED => [],
    STATE_MODEL::CANCELLED => [],
    STATE_MODEL::HALTED => [],
  }.freeze

  # A sign-in flow exists before its root token is issued and is deleted with that token afterward.
  belongs_to :token, class_name: "ClientToken", optional: true
  belongs_to :state, class_name: "ClientSignInFlowState"
  belongs_to :auth_admission_binding, class_name: "ClientAuthAdmissionBinding",
                                      inverse_of: :sign_in_flows, optional: true
  attr_readonly :auth_admission_binding_id, :entry_method

  validates :state_id, inclusion: { in: ->(record) { record.class::STATE_IDS } }
  validates :token_id, uniqueness: true, allow_nil: true, if: :will_save_change_to_token_id?
  validate :completed_state_has_completed_at
  validates :result_digest, length: { maximum: 64 }
  validates :result_digest, uniqueness: true, allow_nil: true
  validates :auth_admission_binding, presence: true, unless: -> { entry_method == "legacy" }
  validates :step, presence: true
  validates :step_version, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  public

  def auth_phase_open?(now)
    AUTH_ACTIVE_STATE_IDS.include?(state_id) && cycle_accessible?(now) && expires_at > now
  end

  def renew_auth_phase!(phase)
    with_cycle_lock do
      unless entry_method != "legacy" && auth_phase_open?(self.class.database_now) && step == phase
        raise FlowInvalidTransition, "Auth phase is unavailable"
      end

      update!(step_version: step_version + 1)
    end
  end

  def record_authentication_evidence!(method:, authenticated_at: nil,
                                      authentication_context: AuthenticationContextValue::NORMAL_KEY)
    raise GovernanceLookupUnavailableError, "Governance authentication evidence verification is unavailable"
  end

  private

  def transition_sign_in_to!(next_status_name, changes: {}, timestamp_fields: [])
    unless %w(EXPIRED CANCELLED HALTED).include?(next_status_name) ||
        (next_status_name == "COMPLETED" && entry_method != "legacy")
      raise GovernanceLookupUnavailableError, "Governance sign-in authority is unavailable"
    end

    super
  end

  def cycle_transition_attributes(next_status_id, now, changes, timestamp_fields: [])
    attributes = super
    if entry_method == "legacy"
      attributes[:step] = "legacy"
    else
      attributes[:step] = STATE_NAMES.fetch(next_status_id).downcase
      attributes[:step_version] = step_version + 1
    end
    attributes
  end

  def cycle_step_for_status(status_id)
    STATE_NAMES.fetch(status_id).downcase
  end
end
