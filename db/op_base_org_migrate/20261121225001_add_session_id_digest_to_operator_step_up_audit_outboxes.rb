# frozen_string_literal: true

class AddSessionIdDigestToOperatorStepUpAuditOutboxes < ActiveRecord::Migration[8.2]
  def change
    add_column(:operator_step_up_audit_outboxes, :session_id_digest, :string, limit: 64)
  end
end
