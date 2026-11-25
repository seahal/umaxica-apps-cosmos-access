# frozen_string_literal: true

class CreateClientOtpVerificationFailures < ActiveRecord::Migration[8.2]
  def change
    create_table(:client_otp_verification_failures, id: :bigserial) do |t|
      t.string(:channel, null: false)
      t.string(:purpose, null: false)
      t.string(:destination_digest, null: false)
      t.integer(:failure_count, null: false)
      t.datetime(:window_expires_at, null: false)
      t.timestamps

      t.index(
        %i(channel purpose destination_digest), unique: true,
                                                name: "idx_client_otp_verification_failures_scope",
      )
      t.index(:window_expires_at)
      t.check_constraint("channel IN ('email', 'telephone')", name: "chk_client_otp_verification_failures_channel")
      t.check_constraint(
        "purpose IN ('sign_up', 'authentication', 'credential_registration', 'enforcement_recovery', " \
        "'withdrawal_reentry')",
        name: "chk_client_otp_verification_failures_purpose",
      )
      t.check_constraint(
        "destination_digest ~ '^[0-9a-f]{64}$'",
        name: "chk_client_otp_verification_failures_digest",
      )
      t.check_constraint("failure_count BETWEEN 1 AND 5", name: "chk_client_otp_verification_failures_count")
    end
  end
end
