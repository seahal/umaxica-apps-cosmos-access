# typed: false
# frozen_string_literal: true

class OperatorTokenDbscCredential < OpBaseOrgRecord
  self.primary_key = :token_id

  validates :secret_digest, :expires_at, presence: true

  belongs_to :token, class_name: "OperatorToken"
  self.filter_attributes += [:secret_digest]
end
