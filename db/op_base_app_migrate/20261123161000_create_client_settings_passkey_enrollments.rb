# frozen_string_literal: true

class CreateClientSettingsPasskeyEnrollments < ActiveRecord::Migration[8.2]
  def change
    create_table(:client_settings_passkey_enrollments) do |t|
      t.string(:browser_digest, limit: 64, null: false, index: { unique: true })
      t.text(:payload, null: false)
      t.datetime(:expires_at, null: false, index: true)
      t.timestamps(null: false)
    end
  end
end
