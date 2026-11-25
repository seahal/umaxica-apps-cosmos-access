# typed: false
# frozen_string_literal: true

class AddAuthenticationSubjectRefToClientAuthCeremonySessions < ActiveRecord::Migration[8.1]
  def change
    add_column(:client_auth_ceremony_sessions, :authentication_subject_ref, :string)

    add_check_constraint(
      :client_auth_ceremony_sessions,
      "authentication_subject_ref IS NULL OR " \
      "(authentication_method = 'passkey' AND " \
      "authentication_subject_ref ~ '^[A-Za-z0-9_-]{21}$')",
      name: "client_auth_ceremony_sessions_subject_ref_valid",
      validate: false,
    )
  end
end
