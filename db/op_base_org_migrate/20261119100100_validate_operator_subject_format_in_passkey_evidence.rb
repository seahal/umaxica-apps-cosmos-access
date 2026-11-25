# frozen_string_literal: true

class ValidateOperatorSubjectFormatInPasskeyEvidence < ActiveRecord::Migration[8.2]
  def up
    validate_check_constraint(
      :operator_auth_ceremony_passkey_evidences, name: "chk_operator_auth_passkey_evidence_shape",
    )
  end

  def down
    # The preceding migration replaces the constraint when rolled back.
  end
end
