# frozen_string_literal: true

class ValidateClientOidcFapiPersistenceForeignKeys < ActiveRecord::Migration[8.2]
  def up
    validate_foreign_key(:client_oidc_par_contexts, name: "fk_client_oidc_par_context_transaction")
    validate_foreign_key(:client_oidc_par_receipts, name: "fk_client_oidc_par_receipt_context")
    validate_foreign_key(:client_oidc_authorization_codes, name: "fk_client_oidc_authorization_code_transaction")
    validate_foreign_key(
      :client_auth_bootstrap_tickets,
      name: "fk_client_auth_bootstrap_tickets_parent_transaction",
    )
    validate_check_constraint(
      :client_oidc_authorization_transactions,
      name: "chk_client_oidc_txns_response_type",
    )
  end

  def down
    # PostgreSQL cannot reverse validation without dropping the constraint.
  end
end
