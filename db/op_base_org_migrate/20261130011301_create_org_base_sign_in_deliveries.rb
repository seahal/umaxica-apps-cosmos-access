# frozen_string_literal: true

class CreateOrgBaseSignInDeliveries < ActiveRecord::Migration[8.2]
  def change
    create_table(:base_sign_in_activation_credentials) do |table|
      table.references(:activation, null: false, index: { unique: true }, foreign_key: { to_table: :base_sign_in_activations })
      table.string(:grant_ref, limit: 21, null: false)
      table.text(:encrypted_credentials, null: false)
      table.timestamptz(:expires_at, null: false, index: true)
    end

    create_table(:base_sign_in_cookie_deliveries) do |table|
      table.references(:activation, null: false, index: { unique: true }, foreign_key: { to_table: :base_sign_in_activations })
      table.string(:locator_digest, limit: 64, null: false, index: { unique: true })
      table.timestamptz(:deadline_at, null: false)
    end

    create_table(:base_sign_in_cookie_delivery_consumptions) do |table|
      table.references(:delivery, null: false, index: { unique: true }, foreign_key: { to_table: :base_sign_in_cookie_deliveries })
      table.timestamptz(:consumed_at, null: false)
    end
  end
end
