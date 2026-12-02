# typed: false
# frozen_string_literal: true

require "test_helper"

class ModelTableFixtureConsistencyTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  # Concrete model renames that intentionally keep their existing physical tables.
  # Renaming these tables requires a separate data migration.
  RETAINED_TABLE_NAMES = {
    "ClientPersona" => "personas",
    "OperatorOrganization" => "organizations",
    "OpAppConsumedJti" => "op_consumed_jtis",
    "OpOrgConsumedJti" => "op_consumed_jtis",
    "OpAppInboundEventReceipt" => "op_inbound_event_receipts",
    "OpOrgInboundEventReceipt" => "op_inbound_event_receipts",
    "RpBaseOrgStepUpAuditOutbox" => "rp_step_up_audit_outboxes",
    "RpBaseOrgStepUpAuditOutboxAttempt" => "rp_step_up_audit_outbox_attempts",
    "RpBaseOrgStepUpAuditOutboxDeliveryState" => "rp_step_up_audit_outbox_delivery_states",
    "RpBaseOrgStepUpState" => "rp_step_up_states",
    "RpBaseOrgStepUpStateStatus" => "rp_step_up_state_statuses",
    "RpBaseOrgStepUpStateTransition" => "rp_step_up_state_transitions",
  }.merge(
    RpCellBinding::CELLS.values.each_with_object({}) do |cell, mapping|
      {
        "#{cell.record_prefix}Principal" => "rp_principals",
        "#{cell.record_prefix}IdentityBinding" => "rp_identity_bindings",
        "#{cell.record_prefix}OpSessionBinding" => "rp_op_session_bindings",
        "#{cell.record_prefix}Session" => "rp_sessions",
        "#{cell.record_prefix}CallbackState" => "rp_callback_states",
        "#{cell.record_prefix}EventReceipt" => "rp_event_receipts",
      }.each { |model, table| mapping[model] = table }
    end,
  ).freeze

  # These approved tables share names across separate App and Org databases.
  BASE_SIGN_IN_TABLE_NAMES = {
    "OpBaseAppSignInActivation" => "base_sign_in_activations",
    "OpBaseAppSignInActivationCredential" => "base_sign_in_activation_credentials",
    "OpBaseAppSignInCookieDelivery" => "base_sign_in_cookie_deliveries",
    "OpBaseAppSignInCookieDeliveryConsumption" => "base_sign_in_cookie_delivery_consumptions",
    "OpBaseAppSignInPriorRevocation" => "base_sign_in_prior_revocations",
    "OpBaseAppSignInReservation" => "base_sign_in_reservations",
    "OpBaseOrgSignInActivation" => "base_sign_in_activations",
    "OpBaseOrgSignInActivationCredential" => "base_sign_in_activation_credentials",
    "OpBaseOrgSignInCookieDelivery" => "base_sign_in_cookie_deliveries",
    "OpBaseOrgSignInCookieDeliveryConsumption" => "base_sign_in_cookie_delivery_consumptions",
    "OpBaseOrgSignInPriorRevocation" => "base_sign_in_prior_revocations",
    "OpBaseOrgSignInReservation" => "base_sign_in_reservations",
  }.freeze

  test "application record table names follow model tableize convention" do
    Rails.application.eager_load!

    approved_names = RETAINED_TABLE_NAMES.merge(BASE_SIGN_IN_TABLE_NAMES)
    mismatches =
      application_record_models.filter_map do |model|
        expected = approved_names.fetch(model.name) { model.name.tableize }
        actual = model.table_name
        "#{model.name}: expected #{expected}, got #{actual}" unless expected == actual
      end

    assert_empty mismatches.sort, "Model/table naming mismatches remain:\n#{mismatches.sort.join("\n")}"
  end

  test "fixture file names map to active record table names" do
    Rails.application.eager_load!

    table_names = application_record_models.map(&:table_name).to_set
    fixture_names = Rails.root.glob("test/fixtures/*.yml").map { |path| path.basename(".yml").to_s }
    missing_tables = fixture_names.reject { |fixture_name| table_names.include?(fixture_name) }

    assert_empty missing_tables.sort,
                 "Fixture files without matching model tables remain:\n#{missing_tables.sort.join("\n")}"
  end

  private

  def application_record_models
    ApplicationRecord.descendants.reject do |model|
      model.abstract_class? || model.name.blank? || model.name.include?("::")
    end
  end
end
