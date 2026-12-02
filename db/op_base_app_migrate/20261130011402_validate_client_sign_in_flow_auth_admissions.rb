# frozen_string_literal: true

class ValidateClientSignInFlowAuthAdmissions < ActiveRecord::Migration[8.2]
  def up
    validate_foreign_key(:client_sign_in_flows, name: "fk_client_sign_in_flow_auth_admission")
    validate_check_constraint(:client_sign_in_flows, name: "chk_client_sign_in_flow_auth_phase")
  end

  def down
    # Rolling back the owning schema migration removes the validated constraints.
  end
end
