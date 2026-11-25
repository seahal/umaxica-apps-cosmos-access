# frozen_string_literal: true

class ValidateOperatorOidcFapiPersistenceForeignKeys < ActiveRecord::Migration[8.2]
  def up
    validate_foreign_key(:operator_oidc_par_contexts, name: "fk_operator_oidc_par_context_transaction")
    validate_foreign_key(:operator_oidc_par_receipts, name: "fk_operator_oidc_par_receipt_context")
    validate_foreign_key(:operator_oidc_authorization_codes, name: "fk_operator_oidc_authorization_code_transaction")
    validate_foreign_key(
      :operator_auth_bootstrap_tickets,
      name: "fk_operator_auth_bootstrap_tickets_parent_transaction",
    )
    validate_check_constraint(
      :operator_oidc_authorization_transactions,
      name: "chk_operator_oidc_txns_response_type",
    )
  end

  def down
    # PostgreSQL cannot reverse validation without dropping the constraint.
  end
end
