# frozen_string_literal: true

class CreateOperatorConsumedPasskeyChallenges < ActiveRecord::Migration[8.2]
  def change
    create_table :operator_consumed_passkey_challenges do |t|
      t.string :challenge_digest, null: false, limit: 64
      t.datetime :expires_at, null: false
    end

    add_index :operator_consumed_passkey_challenges, :challenge_digest, unique: true,
                                                                        name: "idx_operator_consumed_passkey_digest"
    add_index :operator_consumed_passkey_challenges, :expires_at
  end
end
