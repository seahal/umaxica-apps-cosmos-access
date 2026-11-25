# frozen_string_literal: true

class CreateOperatorTokenDbscCredentials < ActiveRecord::Migration[8.2]
  def change
    create_table(:operator_token_dbsc_credentials, id: false) do |t|
      t.primary_key(:token_id, :bigint, null: false, default: nil)
      t.binary(:secret_digest, null: false)
      t.timestamptz(:expires_at, null: false)
      t.check_constraint("octet_length(secret_digest) = 48", name: "operator_dbsc_secret_digest_length")
    end

    add_foreign_key(
      :operator_token_dbsc_credentials, :operator_tokens,
      column: :token_id, on_delete: :cascade, validate: false,
    )
  end
end
