# frozen_string_literal: true

class BindClientSignInFlowsToAuthAdmissions < ActiveRecord::Migration[8.2]
  def change
    add_column(:client_sign_in_flows, :auth_admission_binding_id, :bigint)
    add_column(:client_sign_in_flows, :entry_method, :string, default: "legacy", null: false)
    add_column(:client_sign_in_flows, :step, :string, default: "legacy", null: false)
    add_column(:client_sign_in_flows, :step_version, :integer, default: 0, null: false)
    add_foreign_key(
      :client_sign_in_flows, :client_auth_admission_bindings,
      column: :auth_admission_binding_id, name: "fk_client_sign_in_flow_auth_admission", validate: false,
    )
    add_check_constraint(
      :client_sign_in_flows,
      "step_version >= 0 AND ((auth_admission_binding_id IS NULL AND entry_method = 'legacy' " \
      "AND step = 'legacy' AND step_version = 0) OR (auth_admission_binding_id IS NOT NULL " \
      "AND entry_method <> 'legacy' AND step <> 'legacy'))",
      name: "chk_client_sign_in_flow_auth_phase", validate: false,
    )
  end
end
