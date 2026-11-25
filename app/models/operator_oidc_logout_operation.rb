# typed: false
# frozen_string_literal: true

class OperatorOidcLogoutOperation < OpBaseOrgRecord
  validates :operation_digest, presence: true, length: { is: 64 }, format: { with: /\A[0-9a-f]{64}\z/ }
  validates :root_public_id, presence: true, length: { maximum: 21 }
  validates :outcome, length: { maximum: 9 }, inclusion: { in: %w(pending cancelled stopped) }
  validates :expires_at, presence: true
end
