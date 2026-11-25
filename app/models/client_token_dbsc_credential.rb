# typed: false
# frozen_string_literal: true

class ClientTokenDbscCredential < OpBaseAppRecord
  self.primary_key = :token_id

  belongs_to :token, class_name: "ClientToken"
  self.filter_attributes += [:secret_digest]
end
