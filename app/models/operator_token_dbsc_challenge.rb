# typed: false
# frozen_string_literal: true

class OperatorTokenDbscChallenge < OpBaseOrgRecord
  self.primary_key = %i(token_id purpose)

  validates :purpose, inclusion: { in: %w(registration renewal) }
  validates :challenge, :expires_at, presence: true

  belongs_to :token, class_name: "OperatorToken"
  self.filter_attributes += [:challenge]
end
