# frozen_string_literal: true

class OpAppStepUpRefreshCredential < OpBaseAppRecord
  belongs_to :grant, class_name: "OpAppGrant", inverse_of: :step_up_refresh_credentials

  validates :verifier_digest, presence: true, length: { maximum: 96 }, format: { with: /\A[0-9a-f]{96}\z/ }
  validates :expires_at, presence: true
end
