# frozen_string_literal: true

module Auth
  module App
    class StepUpPasskeysController < ::ApplicationController
      include ::FqdnAvailabilityGate
      include ::RateLimit
      include ::AuthPasskeyBrowserRequestSecurity
      include ::BaseStepUpPasskey

      AUTHENTICATION_MODE = :open
      ADMISSION_SURFACE = "app"
      ADMISSION_RESOURCE_TYPE = "client"

      prepend_before_action :apply_default_no_store
      before_action :apply_auth_passkey_script_free_policy
      before_action :load_step_up_passkey_ceremony
      rescue_from Webauthn::ChallengeStore::ChallengeError, JSON::ParserError,
                  IdentityStepUpCeremonyContract::Error, ActionController::ParameterMissing,
                  with: :refuse_step_up_passkey

      ensure_fqdn_gate_first!
      rate_limit(
        to: 5, within: 1.minute, scope: "auth_app_step_up_passkey",
        store: required_rate_limit_store, with: -> { head :too_many_requests },
      )
      before_action :require_auth_passkey_authenticity_token!,
                    if: -> { action_name.in?(%w(options create)) }
      after_action :allow_auth_passkey_module_script, only: :show, if: :passkey_step_up_available?

      public

      def email
        return redirect_step_up_error(policy_refused: true) unless email_step_up_allowed?

        proof = ClientAuthApiClient.new.call(
          operation: "step_up_email_choices", attributes: { sub: @step_up_ceremony.actor_ref },
        )
        return head :service_unavailable if proof.unavailable?
        return head :forbidden unless proof.verified? && proof.claims["result"] == "available" &&
          proof.claims["sub"] == @step_up_ceremony.actor_ref && proof.claims["choices"].present?

        render "auth/shared/step_up_email", layout: false, locals: { choices: proof.claims.fetch("choices") }
      end

      def send_email_code
        return redirect_step_up_error(policy_refused: true) unless email_step_up_allowed?

        contact_ref = params[:contact_ref]
        return head :bad_request unless contact_ref.is_a?(String) && contact_ref.bytesize == 21
        return head :unprocessable_content unless BaseStepUpEmail.deliver(ceremony: @step_up_ceremony, contact_ref:)

        render "auth/shared/step_up_email", layout: false, locals: { choices: nil }
      rescue BaseStepUpEmail::Refused, ActiveRecord::RecordNotFound
        head :conflict
      end

      def verify_email_code
        return redirect_step_up_error(policy_refused: true) unless email_step_up_allowed?

        code = params[:otp_code]
        return head :bad_request unless code.is_a?(String) && /\A[0-9]{6}\z/.match?(code)
        return head :unprocessable_content unless BaseStepUpEmail.verify(ceremony: @step_up_ceremony, code:)

        redirect_to_step_up_completion
      end

      def totp
        return redirect_step_up_error(policy_refused: true) unless totp_step_up_allowed?

        proof = ClientAuthApiClient.new.call(
          operation: "step_up_totp_choices", attributes: { sub: @step_up_ceremony.actor_ref },
        )
        return head :service_unavailable if proof.unavailable?
        return head :forbidden unless proof.verified? && proof.claims["result"] == "available" &&
          proof.claims["sub"] == @step_up_ceremony.actor_ref && proof.claims["choices"].present?

        render "auth/shared/step_up_totp", layout: false, locals: { choices: proof.claims.fetch("choices") }
      end

      def verify_totp
        return redirect_step_up_error(policy_refused: true) unless totp_step_up_allowed?

        credential_ref = params[:credential_ref]
        otp_code = params[:otp_code]
        return head :bad_request unless credential_ref.is_a?(String) && credential_ref.bytesize == 21 &&
          otp_code.is_a?(String) && /\A[0-9]{6}\z/.match?(otp_code)

        subject = @step_up_ceremony.actor_ref
        proof = ClientAuthApiClient.new.call(
          operation: "step_up_totp_verify", attributes: { sub: subject, credential_ref:, otp_code: },
        )
        return head :service_unavailable if proof.unavailable?
        return head :unprocessable_content unless proof.verified? && proof.claims["result"] == "verified" &&
          proof.claims["sub"] == subject && proof.claims["credential_ref"] == credential_ref

        @step_up_ceremony.record_verification!(
          method: "totp", aal: "aal1", phishing_resistant: false, user_verified: false,
          verified_at: @step_up_ceremony.class.database_now, verified_credential_ref: credential_ref,
        )
        redirect_to_step_up_completion
      end

      private

      def passkey_step_up_available?
        @step_up_ceremony&.allowed_methods_array&.include?("passkey")
      end

      def email_step_up_allowed? = @step_up_ceremony.allowed_methods_array.include?("email_otp")

      def totp_step_up_allowed? = @step_up_ceremony.allowed_methods_array.include?("totp")
    end
  end
end
