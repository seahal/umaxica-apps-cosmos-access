# frozen_string_literal: true

class ValidateEmailAndAppleSubjectsInClientAuthCeremonies < ActiveRecord::Migration[8.2]
  def change
    validate_check_constraint(
      :client_auth_ceremony_sessions,
      name: "client_auth_ceremony_sessions_subject_ref_valid",
    )
  end
end
