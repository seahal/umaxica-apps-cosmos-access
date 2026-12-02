# frozen_string_literal: true

require "test_helper"

# The authority-stop vocabularies map names to fixed ids. A known name resolves; an unknown one is
# refused rather than defaulted, because a stop recorded under a guessed cause would misstate why
# authority ended.
class OpAuthorityStopReferenceValuesTest < ActiveSupport::TestCase
  test "every named cause, scope and participant status resolves to its fixed id" do
    OpAuthorityStopReference::CAUSES.each { |name, id| assert_equal id, OpAuthorityStopReference.cause_id(name) }
    OpAuthorityStopReference::SCOPES.each { |name, id| assert_equal id, OpAuthorityStopReference.scope_id(name) }
    OpAuthorityStopReference::PARTICIPANT_STATUSES.each do |name, id|
      assert_equal id, OpAuthorityStopReference.participant_status_id(name)
    end
    assert_equal OpAuthorityStopReference::CAUSES.fetch("browser_logout"),
                 OpAuthorityStopReference.cause_id(:browser_logout)
  end

  test "an unknown cause, scope or participant status is refused" do
    assert_raises(KeyError) { OpAuthorityStopReference.cause_id("guessed") }
    assert_raises(KeyError) { OpAuthorityStopReference.scope_id("") }
    assert_raises(KeyError) { OpAuthorityStopReference.participant_status_id(nil) }
  end

  [OpAppAuthorityStop, OpOrgAuthorityStop].each do |stop_class|
    test "#{stop_class.name} names its cause from the cause id" do
      OpAuthorityStopReference::CAUSES.each do |name, id|
        assert_equal name, stop_class.new(cause_id: id).cause_name
      end
      assert_nil stop_class.new(cause_id: 0).cause_name
    end
  end

  [OpAppAuthorityStopParticipant, OpOrgAuthorityStopParticipant].each do |participant_class|
    test "#{participant_class.name} is final only once acknowledged, refused or expired" do
      final_ids = OpAuthorityStopReference::FINAL_PARTICIPANT_STATUS_IDS

      OpAuthorityStopReference::PARTICIPANT_STATUSES.each do |name, id|
        assert_equal final_ids.include?(id), participant_class.new(status_id: id).final?, name
      end
      assert_not_predicate participant_class.new(status_id: OpAuthorityStopReference.participant_status_id("pending")),
                           :final?
    end
  end

  [OpAppGovernanceRevocationReceipt, OpOrgGovernanceRevocationReceipt].each do |receipt_class|
    test "#{receipt_class.name} is writable only until it is persisted" do
      receipt = receipt_class.new

      assert_not_predicate receipt, :readonly?
      receipt.define_singleton_method(:persisted?) { true }

      assert_predicate receipt, :readonly?
    end
  end

  [ClientOidcParReceipt, OperatorOidcParReceipt].each do |receipt_class|
    test "#{receipt_class.name} inspect filters its digest and location" do
      expires_at = Time.zone.parse("2026-12-02 00:00:00")
      receipt = receipt_class.new(
        reference_digest: "d" * 32, transaction_id: 42, original_location: "https://rp.example/cb?code=secret",
        expires_at:,
      )

      assert_equal "#<#{receipt_class.name} reference_digest=[FILTERED] transaction_id=42 " \
                   "original_location=[FILTERED] expires_at=#{expires_at.inspect}>", receipt.inspect
      assert_no_match(/dddd|secret/, receipt.inspect)
    end
  end
end
