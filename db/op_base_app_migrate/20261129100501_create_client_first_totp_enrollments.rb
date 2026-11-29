# frozen_string_literal: true

class CreateClientFirstTotpEnrollments < ActiveRecord::Migration[8.2]
  def change
    create_table(:client_first_totp_enrollments) do |t|
      t.string(:browser_digest, limit: 64, null: false, index: { unique: true })
      t.string(:attempt_digest, limit: 64, null: false, index: { unique: true })
      t.text(:payload, null: false)
      t.string(:status, null: false, default: "pending")
      t.integer(:failures, null: false, default: 0)
      t.datetime(:expires_at, null: false, index: true)
      t.timestamps(null: false)
      t.check_constraint("status IN ('pending', 'verified', 'submitted', 'locked')", name: "first_totp_status")
      t.check_constraint("failures BETWEEN 0 AND 5", name: "first_totp_failures")
    end
  end
end
