# frozen_string_literal: true

class ClientOidcStepUpBinding < OpBaseAppRecord
  self.primary_key = :authorization_transaction_id

  belongs_to :authorization_transaction, class_name: "ClientOidcAuthorizationTransaction"
  belongs_to :step_up_ceremony_transaction, class_name: "ClientStepUpCeremonyTransaction"
  belongs_to :grant, class_name: "OpAppGrant"
end
