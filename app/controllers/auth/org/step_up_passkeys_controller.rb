# frozen_string_literal: true

module Auth
  module Org
    class StepUpPasskeysController < ::ApplicationController
      include ::FqdnAvailabilityGate
      include ::RateLimit
      include ::AuthPasskeyBrowserRequestSecurity
      include ::BaseStepUpPasskey

      AUTHENTICATION_MODE = :open
      ADMISSION_SURFACE = "org"
      ADMISSION_RESOURCE_TYPE = "operator"

      prepend_before_action :apply_default_no_store
      before_action :apply_auth_passkey_script_free_policy
      before_action :load_step_up_passkey_ceremony
      rescue_from Webauthn::ChallengeStore::ChallengeError, JSON::ParserError,
                  IdentityStepUpCeremonyContract::Error, ActionController::ParameterMissing,
                  with: :refuse_step_up_passkey

      ensure_fqdn_gate_first!
      rate_limit(
        to: 5, within: 1.minute, scope: "auth_org_step_up_passkey",
        store: required_rate_limit_store, with: -> { head :too_many_requests },
      )
      before_action :require_auth_passkey_authenticity_token!,
                    if: -> { action_name.in?(%w(options create)) }
      after_action :allow_auth_passkey_module_script, only: :show, if: :passkey_step_up_available?

      private

      def passkey_step_up_available?
        @step_up_ceremony&.allowed_methods_array&.include?("passkey")
      end
    end
  end
end
