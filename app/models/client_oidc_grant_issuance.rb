# frozen_string_literal: true

class ClientOidcGrantIssuance < OpBaseAppRecord
  self.primary_key = :authorization_transaction_id

  belongs_to :authorization_transaction, class_name: "ClientOidcAuthorizationTransaction"
  belongs_to :grant, class_name: "OpAppGrant"
end
