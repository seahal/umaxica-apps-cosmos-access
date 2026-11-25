# frozen_string_literal: true

class ClientOidcSignToggleReference < OpBaseAppRecord
  self.primary_key = :reference_digest

  validates :reference_digest, presence: true, length: { is: 32 }
  validates :authorization_transaction_id, :expires_at, presence: true
  validates :entry_intent, length: { maximum: 8 }, inclusion: { in: %w(sign_in sign_up) }
end
