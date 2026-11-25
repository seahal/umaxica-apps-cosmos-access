# frozen_string_literal: true

class AcceptOperatorSubjectFormatInPasskeyEvidence < ActiveRecord::Migration[8.2]
  def change
    remove_check_constraint(
      :operator_auth_ceremony_passkey_evidences,
      "subject_ref ~ '^[A-Za-z0-9_-]{21}$' AND authentication_epoch >= 0",
      name: "chk_operator_auth_passkey_evidence_shape",
    )
    add_check_constraint(
      :operator_auth_ceremony_passkey_evidences,
      "subject_ref ~ '^[0-9A-FGHJKMNPQRSTVWXYZ]{16}$' AND authentication_epoch >= 0",
      name: "chk_operator_auth_passkey_evidence_shape", validate: false,
    )
  end
end
