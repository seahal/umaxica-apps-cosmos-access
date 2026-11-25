# frozen_string_literal: true

class AllowOperatorFapiParOptionalValues < ActiveRecord::Migration[8.2]
  def up
    remove_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_required")
    remove_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_proofs")
    remove_check_constraint(:operator_oidc_par_contexts, name: "chk_operator_oidc_par_context_binding")

    add_check_constraint(
      :operator_oidc_pushed_requests,
      "length(client_id) > 0",
      name: "chk_operator_oidc_pushed_request_required",
      validate: false,
    )
    add_check_constraint(
      :operator_oidc_pushed_requests,
      "(dpop_jkt = '' OR dpop_jkt ~ '^[A-Za-z0-9_-]{43}$') AND " \
      "code_challenge ~ '^[A-Za-z0-9_-]{43}$' AND code_challenge_method = 'S256'",
      name: "chk_operator_oidc_pushed_request_proofs",
      validate: false,
    )
    add_check_constraint(
      :operator_oidc_par_contexts,
      "(dpop_jkt = '' OR dpop_jkt ~ '^[A-Za-z0-9_-]{43}$') AND octet_length(browser_digest) = 32",
      name: "chk_operator_oidc_par_context_binding",
      validate: false,
    )
  end

  def down
    empty_sentinels = select_value(<<~SQL.squish).to_i
      SELECT
        (SELECT count(*) FROM operator_oidc_pushed_requests WHERE dpop_jkt = '' OR state = '' OR nonce = '') +
        (SELECT count(*) FROM operator_oidc_par_contexts WHERE dpop_jkt = '') +
        (SELECT count(*) FROM operator_oidc_authorization_transactions WHERE state = '' OR nonce = '')
    SQL
    if empty_sentinels.positive?
      raise ActiveRecord::IrreversibleMigration,
            "cannot restore required PAR values while empty state, nonce, or DPoP sentinels remain"
    end

    remove_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_required")
    remove_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_proofs")
    remove_check_constraint(:operator_oidc_par_contexts, name: "chk_operator_oidc_par_context_binding")

    add_check_constraint(
      :operator_oidc_pushed_requests,
      "length(client_id) > 0 AND length(state) > 0 AND length(nonce) > 0",
      name: "chk_operator_oidc_pushed_request_required",
      validate: false,
    )
    add_check_constraint(
      :operator_oidc_pushed_requests,
      "dpop_jkt ~ '^[A-Za-z0-9_-]{43}$' AND code_challenge ~ '^[A-Za-z0-9_-]{43}$' AND " \
      "code_challenge_method = 'S256'",
      name: "chk_operator_oidc_pushed_request_proofs",
      validate: false,
    )
    add_check_constraint(
      :operator_oidc_par_contexts,
      "dpop_jkt ~ '^[A-Za-z0-9_-]{43}$' AND octet_length(browser_digest) = 32",
      name: "chk_operator_oidc_par_context_binding",
      validate: false,
    )

    # The sentinel check above proves no row violates the restored constraints.
    validate_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_required")
    validate_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_proofs")
    validate_check_constraint(:operator_oidc_par_contexts, name: "chk_operator_oidc_par_context_binding")
  end
end
