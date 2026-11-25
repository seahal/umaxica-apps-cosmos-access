# frozen_string_literal: true

class CreateOperatorOidcGrantIssuances < ActiveRecord::Migration[8.2]
  def change
    create_table(:operator_oidc_grant_issuances, id: false) do |t|
      t.primary_key(:authorization_transaction_id, :bigint, null: false)
      t.bigint(:grant_id, null: false, index: { unique: true })
      t.foreign_key(:operator_oidc_authorization_transactions, column: :authorization_transaction_id, on_delete: :cascade)
      t.foreign_key(:op_org_grants, column: :grant_id, on_delete: :cascade)
    end
  end
end
