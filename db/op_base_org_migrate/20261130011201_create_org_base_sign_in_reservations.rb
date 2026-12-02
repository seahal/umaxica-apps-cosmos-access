# frozen_string_literal: true

class CreateOrgBaseSignInReservations < ActiveRecord::Migration[8.2]
  def change
    create_table(:base_sign_in_reservations) do |table|
      table.string(:public_id, null: false, limit: 21, index: { unique: true })
      table.references(
        :authorization_transaction, null: false, index: { unique: true },
                                    foreign_key: { to_table: :operator_oidc_authorization_transactions },
      )
      table.string(:client_id, null: false)
      table.string(:subject_ref, null: false, limit: 21)
      table.string(:browser_binding_digest, null: false)
      table.string(:sender_thumbprint, null: false)
      table.bigint(:authentication_evidence_id, null: false)
      table.string(:state, null: false)
      table.timestamptz(:deadline_at, null: false)
      table.integer(:revision, null: false, default: 0)
      table.timestamps
      table.index(%i(subject_ref state deadline_at))
      table.index(%i(state deadline_at))
      table.check_constraint("state IN ('pending', 'activated', 'cancelled', 'expired')", name: "base_sign_in_reservation_state")
      table.check_constraint("revision >= 0", name: "base_sign_in_reservation_revision")
    end

    create_table(:base_sign_in_activations) do |table|
      table.references(
        :reservation, null: false, index: { unique: true },
                      foreign_key: { to_table: :base_sign_in_reservations },
      )
      table.string(:completion_id, null: false, limit: 21, index: { unique: true })
      table.references(:root_session, null: false, foreign_key: { to_table: :operator_tokens })
      table.timestamptz(:activated_at, null: false)
    end

    create_table(:base_sign_in_prior_revocations) do |table|
      table.references(:reservation, null: false, foreign_key: { to_table: :base_sign_in_reservations })
      table.bigint(:prior_root_session_id, null: false)
      table.index(
        %i(reservation_id prior_root_session_id), unique: true,
                                                  name: "index_base_pending_prior_revocations",
      )
    end
  end
end
