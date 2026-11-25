# frozen_string_literal: true

class AddClientOidcSignToggleReferences < ActiveRecord::Migration[8.2]
  def change
    add_column(:client_oidc_pushed_requests, :entry_intent, :string, limit: 8, null: false, default: "omitted")
    add_check_constraint(
      :client_oidc_pushed_requests, "entry_intent IN ('omitted', 'sign_in', 'sign_up')",
      name: :chk_client_oidc_par_entry_intent, validate: false,
    )

    create_table(:client_oidc_sign_toggle_references, id: false) do |t|
      t.binary(:reference_digest, null: false, primary_key: true)
      t.references(
        :authorization_transaction, null: false, index: { unique: true },
                                    foreign_key: { to_table: :client_oidc_authorization_transactions, on_delete: :cascade },
      )
      t.string(:entry_intent, limit: 8, null: false)
      t.datetime(:expires_at, null: false)
      t.index(:expires_at)
      t.check_constraint("octet_length(reference_digest) = 32", name: :chk_client_oidc_toggle_digest)
      t.check_constraint("entry_intent IN ('sign_in', 'sign_up')", name: :chk_client_oidc_toggle_entry_intent)
    end
  end
end
