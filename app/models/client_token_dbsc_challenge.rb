# typed: false
# frozen_string_literal: true

class ClientTokenDbscChallenge < OpBaseAppRecord
  self.primary_key = %i(token_id purpose)

  belongs_to :token, class_name: "ClientToken"
  self.filter_attributes += [:challenge]
end
