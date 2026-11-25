# frozen_string_literal: true

class CreateOperatorOidcLogoutOperations < ActiveRecord::Migration[8.2]
  def change
    create_table :operator_oidc_logout_operations do |t|
      t.string :operation_digest, limit: 64, null: false
      t.string :root_public_id, limit: 21, null: false
      t.string :outcome, limit: 9, null: false
      t.datetime :expires_at, null: false
    end

    add_index :operator_oidc_logout_operations, :operation_digest, unique: true
    add_index :operator_oidc_logout_operations, :expires_at
    add_check_constraint :operator_oidc_logout_operations, "outcome IN ('pending', 'cancelled', 'stopped')",
                         name: "chk_operator_oidc_logout_outcome"
  end
end
