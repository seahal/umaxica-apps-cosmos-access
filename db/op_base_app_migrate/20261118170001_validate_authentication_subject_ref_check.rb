# typed: false
# frozen_string_literal: true

class ValidateAuthenticationSubjectRefCheck < ActiveRecord::Migration[8.1]
  def change
    validate_check_constraint(
      :client_auth_ceremony_sessions,
      name: "client_auth_ceremony_sessions_subject_ref_valid",
    )
  end
end
