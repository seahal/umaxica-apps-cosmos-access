# frozen_string_literal: true

class ValidateAllowOperatorFapiParOptionalValues < ActiveRecord::Migration[8.2]
  def up
    validate_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_required")
    validate_check_constraint(:operator_oidc_pushed_requests, name: "chk_operator_oidc_pushed_request_proofs")
    validate_check_constraint(:operator_oidc_par_contexts, name: "chk_operator_oidc_par_context_binding")
  end

  def down
    # Validation cannot be undone; AllowOperatorFapiParOptionalValues#down replaces these constraints.
  end
end
