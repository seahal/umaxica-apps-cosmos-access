# frozen_string_literal: true

class ValidateOperatorTokenDbscForeignKeys < ActiveRecord::Migration[8.2]
  def up
    validate_foreign_key(:operator_token_dbsc_credentials, :operator_tokens, column: :token_id)
    validate_foreign_key(:operator_token_dbsc_challenges, :operator_tokens, column: :token_id)
  end

  def down
    # Keep the foreign keys enforced until the table-creation migrations are rolled back.
  end
end
