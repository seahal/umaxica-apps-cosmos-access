# typed: false
# frozen_string_literal: true

# Writes OP Chronicle records using scalar references to Governance-owned
# identities. Direct writes preserve those references without loading actor
# records. Best-effort writes store a sanitized Chronicle outbox payload when
# the direct projection fails.
class AuthenticationAuditWriter
  WRITE_FAILED_EVENT = "authentication.audit.write_failed"
  OUTBOX_UNAVAILABLE_EVENT = "authentication.audit.outbox_unavailable"
  OUTBOX_STATUS_PENDING = "pending"

  # OP sessions retain the public ID after its owning database leaves Access.
  def self.write_reference!(audit_class, event_id, subject_type:, subject_public_id:, actor_type:, actor_public_id:,
                            context: {})
    validate_references!(audit_class, subject_public_id, actor_public_id)
    persist_reference!(
      audit_class, event_id,
      subject_type:, subject_public_id:, actor_type:, actor_public_id:, context:,
    )
  end

  # A failed Chronicle projection must not undo an authoritative OP revocation.
  def self.write_reference(audit_class, event_id, subject_type:, subject_public_id:, actor_type:, actor_public_id:,
                           context: {})
    validate_references!(audit_class, subject_public_id, actor_public_id)

    begin
      persist_reference!(
        audit_class, event_id,
        subject_type:, subject_public_id:, actor_type:, actor_public_id:, context:,
      )
      true
    rescue StandardError => e
      event_uuid = SecureRandom.uuid
      notify_write_failed(event_uuid: event_uuid, error_class: e.class.name)
      enqueue_reference_recovery(
        event_uuid: event_uuid, audit_class: audit_class, event_id: event_id,
        subject_type: subject_type, subject_public_id: subject_public_id, actor_type: actor_type,
        actor_public_id: actor_public_id, context: context, error: e,
      )
      false
    end
  end

  def self.validate_references!(audit_class, subject_public_id, actor_public_id)
    raise ArgumentError, "unsupported OP audit model" unless [ClientChronicle, OperatorChronicle].include?(audit_class)

    [subject_public_id, actor_public_id].each do |public_id|
      unless public_id.is_a?(String) && public_id.valid_encoding? && public_id.exclude?("\0") &&
          public_id.present? && public_id.length <= 255
        raise ArgumentError, "Governance public ID must be a nonblank string of at most 255 characters"
      end
    end
  end
  private_class_method :validate_references!

  def self.persist_reference!(audit_class, event_id, subject_type:, subject_public_id:, actor_type:, actor_public_id:,
                              context:)
    ChronicleRecord.connected_to(role: :writing) do
      audit_class.create!(
        event_id: event_id,
        subject_type: subject_type,
        subject_reference_kind: :governance_public_id,
        subject_id: 0,
        subject_public_id: subject_public_id,
        actor_type: actor_type,
        actor_reference_kind: :governance_public_id,
        actor_id: 0,
        actor_public_id: actor_public_id,
        occurred_at: audit_class.database_now,
        context: context,
      )
    end
  end
  private_class_method :persist_reference!

  def self.enqueue_reference_recovery(event_uuid:, audit_class:, event_id:, subject_type:, subject_public_id:,
                                      actor_type:, actor_public_id:, context:, error:)
    ChronicleRecord.connected_to(role: :writing) do
      ChronicleOutboxEntry.create!(
        event: WRITE_FAILED_EVENT, event_uuid: event_uuid, status: OUTBOX_STATUS_PENDING,
        payload: {
          audit_class: audit_class.name,
          event_id: event_id.to_s,
          resource_type: subject_type,
          resource_id: subject_public_id,
          actor_type: actor_type,
          actor_id: actor_public_id,
          context: ChronicleRecordPolicy.sanitize(context),
          error_class: error.class.name,
        },
      )
    end
  rescue StandardError => e
    notify_write_failed(
      event: OUTBOX_UNAVAILABLE_EVENT, event_uuid: event_uuid,
      error_class: e.class.name, manual_recovery_required: true,
    )
    false
  end
  private_class_method :enqueue_reference_recovery

  def self.notify_write_failed(payload)
    Rails.logger.info(JitLogEvent.format(WRITE_FAILED_EVENT, payload))
  rescue StandardError
    false
  end

  private_class_method :notify_write_failed
  public_class_method :write_reference!, :write_reference
end
