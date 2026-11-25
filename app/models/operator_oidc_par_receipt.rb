# frozen_string_literal: true

class OperatorOidcParReceipt < OpBaseOrgRecord
  self.primary_key = :reference_digest

  belongs_to :par_context,
             class_name: "OperatorOidcParContext",
             foreign_key: :transaction_id,
             primary_key: :transaction_id,
             inverse_of: :par_receipt

  validates :reference_digest, presence: true, length: { is: 32 }
  validates :original_location, presence: true, format: { with: %r{\Ahttps://(?:[A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(?::[0-9]+)?(?:[/?\#][\x21-\x7e]*)?\z} }
  validates :expires_at, presence: true

  scope :active_at, ->(time) { where(arel_table[:expires_at].gt(time)) }

  public

  def inspect
    "#<#{self.class.name} reference_digest=[FILTERED] transaction_id=#{transaction_id.inspect} " \
      "original_location=[FILTERED] expires_at=#{expires_at.inspect}>"
  end
end
