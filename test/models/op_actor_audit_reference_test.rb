# frozen_string_literal: true

require "test_helper"

class OpActorAuditReferenceTest < ActiveSupport::TestCase
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  test "client audit event UUID rejects duplicates while historical rows without UUID remain valid" do
    attributes = {
      subject_type: "Client",
      subject_id: "123",
      actor_type: "Client",
      actor_id: "123",
      event_id: ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED,
      occurred_at: Time.current,
    }
    event_uuid = SecureRandom.uuid
    ClientChronicle.create!(**attributes, event_uuid: event_uuid)
    duplicate = ClientChronicle.new(**attributes, event_uuid: event_uuid)

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:event_uuid, :taken)
    assert_raises(ActiveRecord::RecordNotUnique) do
      ClientChronicle.transaction(requires_new: true) { duplicate.save!(validate: false) }
    end
    2.times { assert_predicate ClientChronicle.create!(**attributes, event_uuid: nil), :persisted? }
  end

  test "refresh reuse keeps both realms' historical actor references without resolving retired actors" do
    [
      [ClientToken, ClientChronicle, ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED, "Client", :subject_public_id],
      [OperatorToken, OperatorChronicle, OperatorChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED, "Operator",
       :subject_public_id,],
    ].each do |token_class, audit_class, event_id, historical_type, foreign_key|
      token = token_class.find(ActiveRecord::FixtureSet.identify(:one))
      before = audit_class.where(event_id: event_id).count

      RefreshTokenReuseActivityRecorder.call(token: token, result: "rp_session_revoked")

      assert_equal before + 1, audit_class.where(event_id: event_id).count
      audit = audit_class.where(event_id: event_id).order(id: :desc).first!

      assert_equal token[foreign_key].to_s, audit.subject_public_id
      assert_equal historical_type, audit.subject_type
      assert_equal token[foreign_key].to_s, audit.actor_public_id
      assert_equal historical_type, audit.actor_type
      assert_equal "rp_session_revoked", audit.context.fetch("result")
    end
  end

  test "scalar audit identities remain mandatory after actor navigation is removed" do
    [
      [ClientChronicle, ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED],
      [OperatorChronicle, OperatorChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED],
    ].each do |audit_class, event_id|
      audit = audit_class.new(event_id: event_id, subject_id: "", subject_type: "", actor_id: nil, actor_type: "")

      assert_not audit.valid?
      assert_includes audit.errors.attribute_names, :subject_id
      assert_includes audit.errors.attribute_names, :subject_type
      assert_includes audit.errors.attribute_names, :actor_id
      assert_includes audit.errors.attribute_names, :actor_type
    end
  end

  test "Governance public IDs preserve leading zeroes and accept the two lengths at the upper boundary" do
    ["000123", "x" * 254, "x" * 255].each do |public_id|
      audit = AuthenticationAuditWriter.write_reference!(
        ClientChronicle, ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED,
        subject_type: "Client", subject_public_id: public_id, actor_type: "Client", actor_public_id: public_id,
      ).reload

      assert_equal public_id, audit.subject_public_id
      assert_equal public_id, audit.actor_public_id
      assert_equal "governance_public_id", audit.subject_reference_kind
      assert_equal "governance_public_id", audit.actor_reference_kind
    end
  end

  test "invalid external references fail before the best effort persistence path" do
    [nil, "", " ", 123, "x" * 256].each do |invalid|
      assert_raises(ArgumentError) do
        AuthenticationAuditWriter.write_reference(
          ClientChronicle, ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED,
          subject_type: "Client", subject_public_id: invalid, actor_type: "Client", actor_public_id: "actor-1",
        )
      end
      assert_raises(ArgumentError) do
        AuthenticationAuditWriter.write_reference!(
          ClientChronicle, ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED,
          subject_type: "Client", subject_public_id: "subject-1", actor_type: "Client", actor_public_id: invalid,
        )
      end
    end
  end

  test "a nonnumeric value cannot be cast into the historical numeric reference path" do
    audit = OperatorChronicle.new(
      event_id: OperatorChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED,
      subject_type: "Operator", subject_id: "42external", actor_type: "Operator", actor_id: "42external",
    )

    assert_not audit.valid?
    assert_includes audit.errors.attribute_names, :subject_id
    assert_includes audit.errors.attribute_names, :actor_id
  end

  test "reference audit recovery keeps scalar actor identity and sanitizes its context" do
    event_id = ClientChronicleEvent::REFRESH_TOKEN_REUSE_DETECTED
    before_count = ChronicleOutboxEntry.where(event: AuthenticationAuditWriter::WRITE_FAILED_EVENT).count

    result =
      ClientChronicle.stub(
        :create!, ->(*, **) { raise ActiveRecord::ConnectionNotEstablished, "Chronicle unavailable" },
      ) do
        AuthenticationAuditWriter.write_reference(
          ClientChronicle, event_id,
          subject_type: "Client", subject_public_id: "000123", actor_type: "Client", actor_public_id: "000123",
          context: {
            result: "rp_session_revoked",
            access_token: "test-marker-should-not-survive",
            password: "test-marker-should-not-survive",
          },
        )
      end

    assert_not result
    assert_equal before_count + 1, ChronicleOutboxEntry.where(event: AuthenticationAuditWriter::WRITE_FAILED_EVENT).count
    entry = ChronicleOutboxEntry.where(event: AuthenticationAuditWriter::WRITE_FAILED_EVENT).order(:id).last!

    assert_equal "ClientChronicle", entry.payload.fetch("audit_class")
    assert_equal event_id.to_s, entry.payload.fetch("event_id")
    assert_equal "Client", entry.payload.fetch("resource_type")
    assert_equal "000123", entry.payload.fetch("resource_id")
    assert_equal "Client", entry.payload.fetch("actor_type")
    assert_equal "000123", entry.payload.fetch("actor_id")
    assert_equal "rp_session_revoked", entry.payload.fetch("context").fetch("result")
    assert_not_includes entry.payload.to_json, "test-marker-should-not-survive"
  end
end
