# frozen_string_literal: true

class ReplaceLegacyOperatorOidcResponseTypeConstraints < ActiveRecord::Migration[8.2]
  def up
    incompatible_rows = select_value(<<~SQL.squish).to_i
      SELECT count(*)
      FROM operator_oidc_authorization_transactions
      WHERE response_type <> 'code'
    SQL
    raise ActiveRecord::MigrationError,
          "operator OIDC transactions contain #{incompatible_rows} non-code row(s); preserve audit and invalidate them before cutover" unless
      incompatible_rows.zero?

    remove_check_constraint(
      :operator_oidc_authorization_transactions,
      name: "chk_operator_oidc_txns_response_type",
    )
    add_check_constraint(
      :operator_oidc_authorization_transactions, "response_type = 'code'",
      name: "chk_operator_oidc_txns_response_type", validate: false,
    )
  end

  def down
    remove_check_constraint(
      :operator_oidc_authorization_transactions,
      name: "chk_operator_oidc_txns_response_type",
    )
    add_check_constraint(
      :operator_oidc_authorization_transactions,
      "response_type IN ('code', 'id_token')", name: "chk_operator_oidc_txns_response_type", validate: false,
    )
  end
end
