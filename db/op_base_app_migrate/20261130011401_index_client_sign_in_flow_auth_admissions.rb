# frozen_string_literal: true

class IndexClientSignInFlowAuthAdmissions < ActiveRecord::Migration[8.2]
  disable_ddl_transaction!

  def change
    add_index(
      :client_sign_in_flows, :auth_admission_binding_id,
      name: "idx_client_sign_in_flow_auth_admission", algorithm: :concurrently,
    )
    add_index(
      :client_sign_in_flows, :auth_admission_binding_id, unique: true, algorithm: :concurrently,
                                                         where: "state_id IN (10, 20, 40, 50, 60, 65)", name: "idx_client_sign_in_one_active_per_admission",
    )
  end
end
