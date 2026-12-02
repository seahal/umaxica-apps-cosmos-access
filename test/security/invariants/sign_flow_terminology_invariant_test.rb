# typed: false
# frozen_string_literal: true

require "test_helper"

module Security
  module Invariants
    # adr/sign-flow-terminology.md replaced sentry, guardrail and checkpoint with availability,
    # ingress, eligibility and requirements. The allowed lines are values the database still stores
    # and the name of the error-tracking service; nothing else may reintroduce an old term.
    class SignFlowTerminologyInvariantTest < ActiveSupport::TestCase
      self.fixture_table_names = []

      OLD_TERMS = /sentry|guardrail|checkpoint/i
      SCANNED_ROOTS = %w(app config lib).freeze
      SIGN_UP_STORED_VALUES = /\b(?:GUARDRAIL_PENDING|CHECKPOINT_PENDING)\b|\bSTEPS = %w\(|\bcheckpoint_version\b/
      ALLOWED_LINES = {
        # Sign-up flows persist these status names in `state`, step names in `step`, and the
        # `checkpoint_version` column; renaming them needs a data migration.
        "app/models/client_sign_up_flow.rb" => SIGN_UP_STORED_VALUES,
        "app/models/client_sign_up_flow_status.rb" => SIGN_UP_STORED_VALUES,
        "app/models/operator_sign_up_flow.rb" => SIGN_UP_STORED_VALUES,
        "app/models/operator_sign_up_flow_status.rb" => SIGN_UP_STORED_VALUES,
        "app/models/concerns/flow_sign_up.rb" => SIGN_UP_STORED_VALUES,
        "app/controllers/auth/app/base_app_email_registration_answers_controller.rb" => /::GUARDRAIL_PENDING\b/,
        "app/controllers/auth/app/base_app_telephone_registration_passkeys_controller.rb" => /phase: "guardrail"/,
        "app/controllers/concerns/auth_app_sign_flow_binding.rb" => /"guardrail" => ClientSignUpFlowStatus::GUARDRAIL_PENDING/,
        "app/lib/sign_flow_binding_codec.rb" => /flow\.checkpoint_version\b/,
        "app/values/browser_ceremony_history_value.rb" => /:checkpoint_version\b/,
        "config/routes/auth.rb" => /flow_phase: "guardrail"/,
        # Sentry here is the error-tracking product, not the retired sign-entry term.
        "config/initializers/sentry.rb" => /Sentry|sentry/,
        "config/initializers/opentelemetry.rb" => /Sentry/,
      }.freeze

      test "old sign-flow terms appear only as stored values or the error-tracking product" do
        offenders =
          SCANNED_ROOTS.flat_map { |root| Rails.root.glob("#{root}/**/*").select(&:file?) }.flat_map do |path|
            relative_path = path.relative_path_from(Rails.root).to_s
            allowed = ALLOWED_LINES[relative_path]
            content = File.binread(path).encode("UTF-8", invalid: :replace, undef: :replace)

            content.each_line.with_index(1).filter_map do |line, line_number|
              next unless line.match?(OLD_TERMS)
              next if allowed&.match?(line)

              "#{relative_path}:#{line_number}: #{line.strip}"
            end
          end

        assert_empty offenders, "Use availability, ingress, eligibility or requirements:\n#{offenders.join("\n")}"
      end
    end
  end
end
