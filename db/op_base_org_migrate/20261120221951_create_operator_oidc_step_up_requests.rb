# frozen_string_literal: true

class CreateOperatorOidcStepUpRequests < ActiveRecord::Migration[8.2]
  def change
    create_table(:operator_oidc_step_up_requests, id: false) do |t|
      t.primary_key(:reference_digest, :binary, null: false, limit: 32)
      t.binary(:claims_digest, null: false, limit: 32)
      t.text(:acr, null: false)
      t.datetime(:created_at, null: false, precision: 6)
      t.datetime(:expires_at, null: false, precision: 6)

      t.check_constraint(
        "octet_length(claims_digest) = 32 AND expires_at > created_at",
        name: "chk_operator_oidc_step_up_request_shape",
      )
    end

    add_foreign_key(
      :operator_oidc_step_up_requests, :operator_oidc_pushed_requests,
      column: :reference_digest, primary_key: :reference_digest, on_delete: :cascade, validate: false,
    )
  end
end
