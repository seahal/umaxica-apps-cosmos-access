# frozen_string_literal: true

class ValidateClientOidcParEntryIntent < ActiveRecord::Migration[8.2]
  def up
    validate_check_constraint(:client_oidc_pushed_requests, name: :chk_client_oidc_par_entry_intent)
  end

  def down
    # The preceding migration owns the constraint.
  end
end
