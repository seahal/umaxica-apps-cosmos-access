# typed: false
# frozen_string_literal: true

class ClientTokenDbscChallenge < OpBaseAppRecord
  self.primary_key = %i(token_id purpose)

  validates :purpose, inclusion: { in: %w(registration renewal) }
  validates :challenge, :expires_at, presence: true

  belongs_to :token, class_name: "ClientToken"
  self.filter_attributes += [:challenge]
end
