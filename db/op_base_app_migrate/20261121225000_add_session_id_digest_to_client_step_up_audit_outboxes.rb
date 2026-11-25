# frozen_string_literal: true

class AddSessionIdDigestToClientStepUpAuditOutboxes < ActiveRecord::Migration[8.2]
  def change
    add_column(:client_step_up_audit_outboxes, :session_id_digest, :string, limit: 64)
  end
end
