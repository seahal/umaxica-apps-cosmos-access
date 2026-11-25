# frozen_string_literal: true

class CreateOperatorOidcFapiPersistence < ActiveRecord::Migration[8.2]
  def change
    create_pushed_requests
    constrain_pushed_requests
    create_par_contexts
    constrain_par_contexts
    create_par_receipts
    constrain_par_receipts
    create_authorization_codes
    constrain_authorization_codes
    create_bootstrap_ticket_tables
  end

  private

  def create_pushed_requests
    create_table(:operator_oidc_pushed_requests, id: false) do |t|
      t.primary_key(:reference_digest, :binary, null: false, limit: 32)
      t.text(:issuer, null: false)
      t.string(:realm, null: false, limit: 3)
      t.string(:client_id, null: false, limit: 64)
      t.text(:redirect_uri, null: false)
      t.text(:scope, null: false)
      t.text(:state, null: false)
      t.text(:nonce, null: false)
      t.string(:dpop_jkt, null: false, limit: 43)
      t.string(:code_challenge, null: false, limit: 43)
      t.string(:code_challenge_method, null: false, limit: 8)
      t.string(:prompt, null: false, limit: 16)
      t.integer(:max_age, null: false)
      t.datetime(:created_at, null: false, precision: 6)
      t.datetime(:expires_at, null: false, precision: 6)
    end

    add_index(:operator_oidc_pushed_requests, :expires_at, name: "idx_operator_oidc_pushed_requests_expiry")
  end

  def constrain_pushed_requests
    add_check_constraint(
      :operator_oidc_pushed_requests, "octet_length(reference_digest) = 32",
      name: "chk_operator_oidc_pushed_request_digest",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests, "issuer LIKE 'https://%' AND redirect_uri LIKE 'https://%'",
      name: "chk_operator_oidc_pushed_request_https",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests, "realm = 'org'",
      name: "chk_operator_oidc_pushed_request_realm",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests,
      "length(client_id) > 0 AND length(state) > 0 AND length(nonce) > 0",
      name: "chk_operator_oidc_pushed_request_required",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests, "scope ~ '(^|[[:space:]])openid([[:space:]]|$)'",
      name: "chk_operator_oidc_pushed_request_openid",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests,
      "dpop_jkt ~ '^[A-Za-z0-9_-]{43}$' AND code_challenge ~ '^[A-Za-z0-9_-]{43}$' AND code_challenge_method = 'S256'",
      name: "chk_operator_oidc_pushed_request_proofs",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests,
      "prompt IN ('omitted', 'none', 'login') AND max_age >= -1",
      name: "chk_operator_oidc_pushed_request_options",
    )
    add_check_constraint(
      :operator_oidc_pushed_requests, "expires_at = created_at + interval '60 seconds'",
      name: "chk_operator_oidc_pushed_request_expiry",
    )
  end

  def create_par_contexts
    create_table(:operator_oidc_par_contexts, id: false) do |t|
      t.primary_key(:transaction_id, :bigint, null: false)
      t.text(:issuer, null: false)
      t.string(:realm, null: false, limit: 3)
      t.string(:dpop_jkt, null: false, limit: 43)
      t.string(:prompt, null: false, limit: 16)
      t.integer(:max_age, null: false)
      t.binary(:browser_digest, null: false, limit: 32)
    end

    add_foreign_key(
      :operator_oidc_par_contexts, :operator_oidc_authorization_transactions,
      column: :transaction_id, on_delete: :cascade,
      name: "fk_operator_oidc_par_context_transaction", validate: false,
    )
  end

  def constrain_par_contexts
    add_check_constraint(
      :operator_oidc_par_contexts, "issuer LIKE 'https://%' AND realm = 'org'",
      name: "chk_operator_oidc_par_context_issuer_realm",
    )
    add_check_constraint(
      :operator_oidc_par_contexts,
      "dpop_jkt ~ '^[A-Za-z0-9_-]{43}$' AND octet_length(browser_digest) = 32",
      name: "chk_operator_oidc_par_context_binding",
    )
    add_check_constraint(
      :operator_oidc_par_contexts, "prompt IN ('omitted', 'none', 'login') AND max_age >= -1",
      name: "chk_operator_oidc_par_context_options",
    )
  end

  def create_par_receipts
    create_table(:operator_oidc_par_receipts, id: false) do |t|
      t.primary_key(:reference_digest, :binary, null: false, limit: 32)
      t.bigint(:transaction_id, null: false)
      t.text(:original_location, null: false)
      t.datetime(:expires_at, null: false, precision: 6)
    end

    add_index(
      :operator_oidc_par_receipts, :transaction_id, unique: true,
                                                    name: "idx_operator_oidc_par_receipts_transaction",
    )
    add_index(:operator_oidc_par_receipts, :expires_at, name: "idx_operator_oidc_par_receipts_expiry")
    add_foreign_key(
      :operator_oidc_par_receipts, :operator_oidc_par_contexts,
      column: :transaction_id, primary_key: :transaction_id, on_delete: :cascade,
      name: "fk_operator_oidc_par_receipt_context", validate: false,
    )
  end

  def constrain_par_receipts
    add_check_constraint(
      :operator_oidc_par_receipts, "octet_length(reference_digest) = 32",
      name: "chk_operator_oidc_par_receipt_digest",
    )
    add_check_constraint(
      :operator_oidc_par_receipts, "original_location LIKE 'https://%'",
      name: "chk_operator_oidc_par_receipt_https",
    )
  end

  def create_authorization_codes
    create_table(:operator_oidc_authorization_codes, id: false) do |t|
      t.primary_key(:transaction_id, :bigint, null: false)
      t.binary(:code_digest, null: false, limit: 32)
      t.datetime(:issued_at, null: false, precision: 6)
      t.datetime(:expires_at, null: false, precision: 6)
    end

    add_index(
      :operator_oidc_authorization_codes, :code_digest, unique: true,
                                                        name: "idx_operator_oidc_authorization_codes_digest",
    )
    add_index(
      :operator_oidc_authorization_codes, :expires_at,
      name: "idx_operator_oidc_authorization_codes_expiry",
    )
    add_foreign_key(
      :operator_oidc_authorization_codes, :operator_oidc_authorization_transactions,
      column: :transaction_id, on_delete: :cascade,
      name: "fk_operator_oidc_authorization_code_transaction", validate: false,
    )
  end

  def constrain_authorization_codes
    add_check_constraint(
      :operator_oidc_authorization_codes, "octet_length(code_digest) = 32",
      name: "chk_operator_oidc_authorization_code_digest",
    )
    add_check_constraint(
      :operator_oidc_authorization_codes,
      "issued_at < expires_at AND expires_at <= issued_at + interval '60 seconds'",
      name: "chk_operator_oidc_authorization_code_expiry",
    )
  end

  def create_bootstrap_ticket_tables
    create_bootstrap_ticket_table(:operator_visa_bootstrap_tickets)
    create_bootstrap_ticket_table(:operator_auth_bootstrap_tickets, parent_transaction: true)
  end

  def create_bootstrap_ticket_table(table_name, parent_transaction: false)
    create_table(table_name, id: false) do |t|
      t.primary_key(:parent_digest, :binary, null: false, limit: 32)
      t.binary(:ticket_digest, null: false, limit: 32)
      t.binary(:cookie_digest, null: false, limit: 32)
      t.bigint(:parent_transaction_id, null: false) if parent_transaction
      t.datetime(:issued_at, null: false, precision: 6)
      t.datetime(:expires_at, null: false, precision: 6)
      t.string(:status, null: false, limit: 8)
    end

    add_index(table_name, :ticket_digest, unique: true, name: "idx_#{table_name}_ticket_digest")
    add_index(table_name, :expires_at, name: "idx_#{table_name}_expiry")
    create_auth_bootstrap_parent_reference(table_name) if parent_transaction
    add_check_constraint(
      table_name,
      "octet_length(parent_digest) = 32 AND octet_length(ticket_digest) = 32 AND octet_length(cookie_digest) = 32",
      name: "chk_#{table_name}_digests",
    )
    add_check_constraint(
      table_name, "issued_at < expires_at AND status IN ('issued', 'spent')",
      name: "chk_#{table_name}_lifecycle",
    )
  end

  def create_auth_bootstrap_parent_reference(table_name)
    add_index(
      table_name, :parent_transaction_id, unique: true,
                                          name: "idx_#{table_name}_parent_transaction",
    )
    add_foreign_key(
      table_name, :operator_oidc_authorization_transactions,
      column: :parent_transaction_id, on_delete: :cascade,
      name: "fk_#{table_name}_parent_transaction", validate: false,
    )
  end
end
