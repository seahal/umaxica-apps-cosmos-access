# frozen_string_literal: true

class CreateClientSettingsPasskeyCandidates < ActiveRecord::Migration[8.2]
  def change
    create_table(:client_settings_passkey_candidates) do |t|
      t.references(
        :enrollment,
        null: false,
        index: { unique: true },
        foreign_key: { to_table: :client_settings_passkey_enrollments, on_delete: :cascade },
      )
      t.text(:payload, null: false)
      t.timestamps(null: false)
    end
  end
end
