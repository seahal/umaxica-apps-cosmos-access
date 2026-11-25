# frozen_string_literal: true

class ValidateAllowClientFapiParOptionalValues < ActiveRecord::Migration[8.2]
  def up
    validate_check_constraint(:client_oidc_pushed_requests, name: "chk_client_oidc_pushed_request_required")
    validate_check_constraint(:client_oidc_pushed_requests, name: "chk_client_oidc_pushed_request_proofs")
    validate_check_constraint(:client_oidc_par_contexts, name: "chk_client_oidc_par_context_binding")
  end

  def down
    # Validation cannot be undone; AllowClientFapiParOptionalValues#down replaces these constraints.
  end
end
