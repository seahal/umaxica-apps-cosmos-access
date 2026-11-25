# typed: false
# frozen_string_literal: true

class OperatorTokenDbscCredential < OpBaseOrgRecord
  self.primary_key = :token_id

  belongs_to :token, class_name: "OperatorToken"
  self.filter_attributes += [:secret_digest]
end
