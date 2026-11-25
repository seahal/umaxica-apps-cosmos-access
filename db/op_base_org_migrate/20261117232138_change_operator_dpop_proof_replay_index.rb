# frozen_string_literal: true

class ChangeOperatorDpopProofReplayIndex < ActiveRecord::Migration[8.2]
  disable_ddl_transaction!

  def up
    add_index(
      :operator_dpop_proof_states, %i(jkt jti), unique: true,
                                                where: "jti IS NOT NULL AND jkt IS NOT NULL",
                                                name: "idx_operator_dpop_proof_states_jkt_jti",
                                                algorithm: :concurrently,
    )
    remove_index(
      :operator_dpop_proof_states, name: "index_operator_dpop_proof_states_on_jti",
                                   algorithm: :concurrently,
    )
  end

  def down
    add_index(
      :operator_dpop_proof_states, :jti, unique: true, where: "jti IS NOT NULL",
                                         name: "index_operator_dpop_proof_states_on_jti",
                                         algorithm: :concurrently,
    )
    remove_index(
      :operator_dpop_proof_states, name: "idx_operator_dpop_proof_states_jkt_jti",
                                   algorithm: :concurrently,
    )
  end
end
