# frozen_string_literal: true

class CreateClientOidcStepUpRequests < ActiveRecord::Migration[8.2]
  def change
    create_table(:client_oidc_step_up_requests, id: false) do |t|
      t.primary_key(:reference_digest, :binary, null: false, limit: 32)
      t.binary(:claims_digest, null: false, limit: 32)
      t.text(:acr, null: false)
      t.datetime(:created_at, null: false, precision: 6)
      t.datetime(:expires_at, null: false, precision: 6)

      t.check_constraint(
        "octet_length(claims_digest) = 32 AND expires_at > created_at",
        name: "chk_client_oidc_step_up_request_shape",
      )
    end

    add_foreign_key(
      :client_oidc_step_up_requests, :client_oidc_pushed_requests,
      column: :reference_digest, primary_key: :reference_digest, on_delete: :cascade, validate: false,
    )
  end
end
