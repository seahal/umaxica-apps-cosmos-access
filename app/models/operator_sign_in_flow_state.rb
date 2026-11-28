# typed: false
# frozen_string_literal: true

class OperatorSignInFlowState < OpBaseOrgRecord
  include ReferenceRecord

  self.record_timestamps = false

  PRIMARY_PENDING = 10
  MFA_PENDING = 20
  SESSION_LIMIT_PENDING = 30
  ELIGIBILITY_PENDING = 40
  SESSION_ISSUANCE_PENDING = 50
  REQUIREMENTS_PENDING = 60
  SELECTOR_PENDING = 65
  DASHBOARD_PENDING = 70
  RETURN_PENDING = 80
  COMPLETED = 100
  FAILED = 900
  EXPIRED = 910
  CANCELLED = 920
  HALTED = 930
  DEFAULTS = [
    PRIMARY_PENDING,
    MFA_PENDING,
    SESSION_LIMIT_PENDING,
    ELIGIBILITY_PENDING,
    SESSION_ISSUANCE_PENDING,
    REQUIREMENTS_PENDING,
    SELECTOR_PENDING,
    DASHBOARD_PENDING,
    RETURN_PENDING,
    COMPLETED,
    FAILED,
    EXPIRED,
    CANCELLED,
    HALTED,
  ].freeze

  has_many :operator_sign_in_flows,
           foreign_key: :state_id,
           dependent: :restrict_with_error,
           inverse_of: :state
end
