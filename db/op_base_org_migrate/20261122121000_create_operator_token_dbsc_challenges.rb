# frozen_string_literal: true

class CreateOperatorTokenDbscChallenges < ActiveRecord::Migration[8.2]
  def change
    create_table(:operator_token_dbsc_challenges, id: false) do |t|
      t.primary_keys(%i(token_id purpose))
      t.bigint(:token_id, null: false)
      t.text(:purpose, null: false)
      t.text(:challenge, null: false)
      t.timestamptz(:expires_at, null: false)
      t.check_constraint("purpose IN ('registration', 'renewal')", name: "operator_dbsc_challenge_purpose")
    end

    add_foreign_key(
      :operator_token_dbsc_challenges, :operator_tokens,
      column: :token_id, on_delete: :cascade, validate: false,
    )
  end
end
