# frozen_string_literal: true

class OperatorVisaBootstrapTicket < OpBaseOrgRecord
  self.primary_key = :parent_digest

  validates :parent_digest, :ticket_digest, :cookie_digest, presence: true, length: { is: 32 }
  validates :issued_at, :expires_at, presence: true
  validates :expires_at, comparison: { greater_than: :issued_at }, if: -> { issued_at && expires_at }
  validates :status, length: { maximum: 8 }, inclusion: { in: %w(issued spent) }
end
