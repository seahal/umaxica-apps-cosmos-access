# frozen_string_literal: true

class OperatorOidcStepUpBinding < OpBaseOrgRecord
  self.primary_key = :authorization_transaction_id

  belongs_to :authorization_transaction, class_name: "OperatorOidcAuthorizationTransaction"
  belongs_to :step_up_ceremony_transaction, class_name: "OperatorStepUpCeremonyTransaction"
  belongs_to :grant, class_name: "OpOrgGrant"
end
