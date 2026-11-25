# typed: false
# frozen_string_literal: true

class OperatorTokenDbscChallenge < OpBaseOrgRecord
  self.primary_key = %i(token_id purpose)

  belongs_to :token, class_name: "OperatorToken"
  self.filter_attributes += [:challenge]
end
