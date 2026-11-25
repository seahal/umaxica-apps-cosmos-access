# frozen_string_literal: true

class AddAuthenticationEpochToClientAuthCeremonySessions < ActiveRecord::Migration[8.2]
  def up
    add_column(:client_auth_ceremony_sessions, :authentication_epoch, :bigint)
    add_check_constraint(
      :client_auth_ceremony_sessions,
      "(authentication_subject_ref IS NULL AND authentication_epoch IS NULL) OR " \
      "(authentication_subject_ref IS NOT NULL AND authentication_epoch IS NOT NULL AND authentication_epoch >= 0)",
      name: "client_auth_ceremony_sessions_authentication_epoch",
      validate: false,
    )
  end

  def down
    remove_check_constraint(
      :client_auth_ceremony_sessions,
      name: "client_auth_ceremony_sessions_authentication_epoch",
    )
    remove_column(:client_auth_ceremony_sessions, :authentication_epoch)
  end
end
