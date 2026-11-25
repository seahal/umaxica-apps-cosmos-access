# typed: false
# frozen_string_literal: true

class OperatorOidcAuthorizationCode < OpBaseOrgRecord
  include OidcAuthorizationCodeIssuance

  belongs_to :authorization_transaction,
             class_name: "OperatorOidcAuthorizationTransaction",
             foreign_key: :transaction_id,
             inverse_of: :authorization_code

  validates :code_digest, presence: true, uniqueness: true, length: { is: 32 }
  validates :issued_at, :expires_at, presence: true
  validate :expiry_is_bounded

  private

  def expiry_is_bounded
    return if issued_at.blank? || expires_at.blank?
    return if issued_at < expires_at && expires_at <= issued_at + 60.seconds

    errors.add(:expires_at, "must be after issue and no more than 60 seconds later")
  end
end
