# frozen_string_literal: true

require "digest"

class BaseStepUpAudit
  def self.record!(authorization:, ceremony:, grant:, event_type:, reason_code:, payload:)
    StepUpAuditOutboxWriter.call(
      source_key: "op_#{ceremony.surface}", realm: ceremony.surface.upcase,
      client_id: authorization.client_id, subject_ref: ceremony.actor_ref,
      context_ref: ceremony.transaction_id, session_id_digest: Digest::SHA256.hexdigest(grant.public_id),
      event_type:, reason_code:, payload:,
    )
  end

  def self.record_admission_refusal!(surface:, pending:, grant:)
    context_ref = state_reference(pending)
    StepUpAuditOutboxWriter.call(
      source_key: "op_#{surface}", realm: surface.upcase,
      client_id: pending.client_id, subject_ref: grant.subject_public_id,
      context_ref:, session_id_digest: Digest::SHA256.hexdigest(grant.public_id),
      event_type: "step_up.failed", reason_code: "policy_refused",
      payload: { op_context_ref: context_ref, failure_code: "policy_refused" },
    )
  end

  # The RP sends OAuth state, while the audit contract carries a short opaque reference.
  def self.state_reference(authorization)
    Digest::SHA256.hexdigest(authorization.state).first(21)
  end

  public_class_method :record!, :record_admission_refusal!, :state_reference
end
