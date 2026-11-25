# frozen_string_literal: true

class AllowSecretSubjectsInClientAuthCeremonies < ActiveRecord::Migration[8.2]
  TABLE = :client_auth_ceremony_sessions
  CONSTRAINT = "client_auth_ceremony_sessions_subject_ref_valid"

  def up
    remove_check_constraint TABLE, name: CONSTRAINT
    add_check_constraint TABLE, <<~SQL.squish, name: CONSTRAINT, validate: false
      authentication_subject_ref IS NULL OR (
        authentication_subject_ref ~ '^[A-Za-z0-9_-]{21}$' AND (
          authentication_method = 'passkey' OR
          (authentication_method IN ('google', 'apple', 'email', 'secret') AND admission_purpose = 'authentication_handoff')
        )
      )
    SQL
  end

  def down
    remove_check_constraint TABLE, name: CONSTRAINT
    add_check_constraint TABLE, <<~SQL.squish, name: CONSTRAINT, validate: false
      authentication_subject_ref IS NULL OR (
        authentication_subject_ref ~ '^[A-Za-z0-9_-]{21}$' AND (
          authentication_method = 'passkey' OR
          (authentication_method IN ('google', 'apple', 'email') AND admission_purpose = 'authentication_handoff')
        )
      )
    SQL
    validate_check_constraint TABLE, name: CONSTRAINT
  end
end
