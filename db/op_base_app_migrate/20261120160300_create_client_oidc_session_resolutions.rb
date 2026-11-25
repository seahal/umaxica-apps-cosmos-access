# frozen_string_literal: true

class CreateClientOidcSessionResolutions < ActiveRecord::Migration[8.2]
  def change
    create_table(:client_oidc_session_resolutions) do |t|
      t.references(
        :transaction, null: false, index: { unique: true },
                      foreign_key: { to_table: :client_oidc_authorization_transactions,
                                     on_delete: :cascade, },
      )
      t.references(
        :admission_binding, null: false,
                            foreign_key: { to_table: :client_auth_admission_bindings,
                                           on_delete: :cascade, },
      )
      t.string(:subject_public_id, null: false, limit: 21)
      t.integer(:result_generation, null: false)
      t.datetime(:expires_at, null: false)
      t.string(:status, null: false, limit: 9)
      t.index(:subject_public_id, unique: true, where: "status = 'pending'", name: :uidx_client_oidc_resolution_pending)
      t.check_constraint(
        "status IN ('pending', 'resolved', 'cancelled', 'expired')",
        name: :chk_client_oidc_resolution_status,
      )
      t.check_constraint("result_generation > 0", name: :chk_client_oidc_resolution_generation)
      t.check_constraint("subject_public_id ~ '^[A-Za-z0-9_-]{21}$'", name: :chk_client_oidc_resolution_subject)
    end
  end
end
