# typed: false
# frozen_string_literal: true

class ClientAuthAdmissionBinding < OpBaseAppRecord
  include AuthAdmissionBinding

  class SignMethodAlreadyStarted < StandardError; end

  has_many :visa_social_link_admissions,
           class_name: "ClientVisaSocialLinkAdmission",
           foreign_key: :auth_admission_binding_id,
           inverse_of: :auth_admission_binding,
           dependent: :restrict_with_error
  has_many :visa_sensitive_admissions,
           class_name: "ClientVisaSensitiveAdmission",
           foreign_key: :auth_admission_binding_id,
           inverse_of: :auth_admission_binding,
           dependent: :restrict_with_error
  has_many :sign_up_flows,
           class_name: "ClientSignUpFlow",
           foreign_key: :auth_admission_binding_id,
           inverse_of: :auth_admission_binding,
           dependent: :restrict_with_exception
  has_many :sign_in_flows,
           class_name: "ClientSignInFlow",
           foreign_key: :auth_admission_binding_id,
           inverse_of: :auth_admission_binding,
           dependent: :restrict_with_exception
  attribute :status_id, default: AuthAdmissionBinding::ISSUED_STATUS_ID

  belongs_to :authorization_transaction, class_name: "ClientOidcAuthorizationTransaction", optional: true
  belongs_to :step_up_ceremony_transaction, class_name: "ClientStepUpCeremonyTransaction", optional: true
  belongs_to :base_token, class_name: "ClientToken", optional: true
  belongs_to :auth_ceremony_session, class_name: "ClientAuthCeremonySession", optional: true
  belongs_to :admitted_auth_ceremony_session, class_name: "ClientAuthCeremonySession", optional: true
  belongs_to :status, class_name: "ClientAuthAdmissionBindingStatus",
                      inverse_of: :client_auth_admission_bindings, optional: false

  validates :entry_ref, presence: true, uniqueness: true
  validates :confirmation_ref, uniqueness: true, allow_nil: true
  validates :authorization_transaction_id,
            uniqueness: {
              scope: :purpose,
              conditions: -> {
                where.not(authorization_transaction_id: nil)
                  .where(status_id: AuthAdmissionBinding::ACTIVE_STATUS_IDS)
              },
            },
            allow_nil: true, if: :active?
  validates :step_up_ceremony_transaction_id,
            uniqueness: {
              scope: :purpose,
              conditions: -> {
                where.not(step_up_ceremony_transaction_id: nil)
                  .where(status_id: AuthAdmissionBinding::ACTIVE_STATUS_IDS)
              },
            },
            allow_nil: true, if: :active?
  validates :purpose, presence: true
  validates :base_browser_digest, presence: true, length: { is: 64 }
  validates :expires_at, :curfew_at, :entry_intent, :created_at, :updated_at, presence: true
  validates :status_id, inclusion: { in: AuthAdmissionBinding::STATUS_IDS }
  validate :validate_entry_intent
  validate :validate_parent_shape
  validate :validate_purpose_parent
  validate :validate_base_token_requirement
  validate :validate_auth_proof_pair
  validate :validate_redemption_pair
  before_update :reject_immutable_fact_changes

  public

  def sign_method_started?
    sign_in_flows.exists? || sign_up_flows.exists?
  end

  def registration_sign_in_entry?(reference)
    reference == entry_ref && !sign_in_flows.exists? &&
      sign_up_flows.exists?(status_id: ClientSignUpFlowStatus::COMPLETED)
  end

  def claim_sign_in_method!(method:, phase:, nonce_digest:, now:, expires_at:, registration_reference:)
    with_lock do
      if sign_method_started? && !registration_sign_in_entry?(registration_reference)
        raise SignMethodAlreadyStarted, "authentication already started"
      end

      sign_in_flows.create!(
        entry_method: method, step: phase, nonce_digest:, issued_at: now, expires_at:,
      )
    end
  end

  def claim_contact_sign_up!(method:, nonce_digest:, now:, expires_at:)
    with_lock do
      if sign_method_started?
        raise SignMethodAlreadyStarted, "registration already started"
      end

      flow = sign_up_flows.create!(
        entry_method: method, step: "start", nonce_digest:, issued_at: now, expires_at:,
      )
      flow.advance_sign_up_to_contact!
      flow
    end
  end

  class << self
    public

    def auth_admission_surface_name = "app"

    def auth_admission_base_token_class = ClientToken

    def auth_admission_session_class = ClientAuthCeremonySession

    def connection_owner = OpBaseAppRecord
  end
end
