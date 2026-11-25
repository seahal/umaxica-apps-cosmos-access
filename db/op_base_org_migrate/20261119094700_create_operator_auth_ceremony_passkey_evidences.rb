# frozen_string_literal: true

class CreateOperatorAuthCeremonyPasskeyEvidences < ActiveRecord::Migration[8.1]
  def change
    create_table(:operator_auth_ceremony_passkey_evidences) do |t|
      t.references(:operator_auth_ceremony_session, null: false, index: false,
                                                   foreign_key: { on_delete: :cascade })
      t.string(:subject_ref, null: false, limit: 21)
      t.bigint(:authentication_epoch, null: false)
    end
    add_index(:operator_auth_ceremony_passkey_evidences, :operator_auth_ceremony_session_id, unique: true,
                                                                                             name: "idx_operator_auth_passkey_evidence_session")
    add_check_constraint(
      :operator_auth_ceremony_passkey_evidences,
      "subject_ref ~ '^[A-Za-z0-9_-]{21}$' AND authentication_epoch >= 0",
      name: "chk_operator_auth_passkey_evidence_shape",
    )
  end
end
