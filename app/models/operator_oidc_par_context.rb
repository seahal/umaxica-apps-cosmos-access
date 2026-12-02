# frozen_string_literal: true

class OperatorOidcParContext < OpBaseOrgRecord
  self.primary_key = :transaction_id

  belongs_to :authorization_transaction,
             class_name: "OperatorOidcAuthorizationTransaction",
             foreign_key: :transaction_id,
             inverse_of: :par_context

  has_one :par_receipt,
          class_name: "OperatorOidcParReceipt",
          foreign_key: :transaction_id,
          primary_key: :transaction_id,
          inverse_of: :par_context,
          dependent: :destroy

  validates :issuer, presence: true, format: { with: %r{\Ahttps://(?:[A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(?::[0-9]+)?(?:[/?\#][\x21-\x7e]*)?\z} }
  validates :realm, length: { is: 3 }, inclusion: { in: %w(org) }
  validates :dpop_jkt, exclusion: { in: [nil] }, length: { maximum: 43 }, format: { with: /\A(?:[A-Za-z0-9_-]{43})?\z/ }
  validates :prompt, length: { maximum: 16 }, inclusion: { in: %w(omitted none login create) }
  validates :max_age, numericality: { only_integer: true, greater_than_or_equal_to: -1 }
  validates :browser_digest, presence: true, length: { is: 32 }
end
