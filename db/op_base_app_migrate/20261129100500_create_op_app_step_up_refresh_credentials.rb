# frozen_string_literal: true

class CreateOpAppStepUpRefreshCredentials < ActiveRecord::Migration[8.2]
  def change
    create_table(:op_app_step_up_refresh_credentials) do |t|
      t.references(:grant, null: false, index: false, foreign_key: { to_table: :op_app_grants, on_delete: :cascade })
      t.string(:verifier_digest, limit: 96, null: false)
      t.datetime(:expires_at, null: false)

      t.index(%i(grant_id verifier_digest), unique: true)
      t.index(%i(grant_id expires_at))
    end
  end
end
