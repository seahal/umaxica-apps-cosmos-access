# frozen_string_literal: true

class CreateOperatorOidcStepUpBindings < ActiveRecord::Migration[8.2]
  def change
    create_table(:operator_oidc_step_up_bindings, id: false) do |t|
      t.primary_key(:authorization_transaction_id, :bigint, null: false)
      t.bigint(:step_up_ceremony_transaction_id, null: false, index: { unique: true })
      t.bigint(:grant_id, null: false, index: true)
    end
    add_foreign_key(
      :operator_oidc_step_up_bindings, :operator_oidc_authorization_transactions,
      column: :authorization_transaction_id, on_delete: :cascade, validate: false,
    )
    add_foreign_key(
      :operator_oidc_step_up_bindings, :operator_step_up_ceremony_transactions,
      column: :step_up_ceremony_transaction_id, on_delete: :cascade, validate: false,
    )
    add_foreign_key(
      :operator_oidc_step_up_bindings, :op_org_grants,
      column: :grant_id, on_delete: :cascade, validate: false,
    )
  end
end
