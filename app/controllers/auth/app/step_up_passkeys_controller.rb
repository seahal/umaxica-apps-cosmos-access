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
      rescue_from Webauthn::ChallengeStore::ChallengeError, JSON::ParserError,
                  IdentityStepUpCeremonyContract::Error, ActionController::ParameterMissing,
                  with: :refuse_step_up_passkey
      rescue_from RateLimit::CounterUnavailable, with: :rate_limit_unavailable

      ensure_fqdn_gate_first!
      rate_limit(
        to: 5, within: 1.minute, scope: "auth_app_step_up_passkey",
        only: %i(options create send_email_code verify_email_code verify_totp),
        store: required_rate_limit_store, with: -> { head :too_many_requests },
      )
      rate_limit(
        to: 20, within: 1.minute, scope: "auth_app_step_up_navigation",
        only: %i(show email totp cancel),
        store: required_rate_limit_store, with: -> { head :too_many_requests },
      )
      before_action :load_step_up_passkey_ceremony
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
        return head :bad_request unless step_up_contact_ref?(contact_ref)
        return head :unprocessable_content unless BaseStepUpEmail.deliver(ceremony: @step_up_ceremony, contact_ref:)

        render_step_up_email_code(contact_ref:)
      rescue BaseStepUpEmail::CoolingDown
        render_step_up_email_code(contact_ref:, status: :too_many_requests, resend_wait: true)
      rescue BaseStepUpEmail::ResendLimitReached
        render_step_up_email_code(contact_ref:, status: :unprocessable_content, resend_limit_reached: true)
      rescue BaseStepUpEmail::Unavailable
        head :service_unavailable
      rescue BaseStepUpEmail::Refused, ActiveRecord::RecordNotFound
        head :conflict
      end

      def verify_email_code
        return redirect_step_up_error(policy_refused: true) unless email_step_up_allowed?

        code = params[:otp_code]
        return head :bad_request unless code.is_a?(String) && /\A[0-9]{6}\z/.match?(code)

        unless BaseStepUpEmail.verify(ceremony: @step_up_ceremony, code:)
          contact_ref = params[:contact_ref]
          contact_ref = nil unless step_up_contact_ref?(contact_ref)
          return render_step_up_email_code(contact_ref:, status: :unprocessable_content, invalid_code: true)
        end

        redirect_to_step_up_completion
      end

      def totp
        return redirect_step_up_error(policy_refused: true) unless totp_step_up_allowed?

        render_step_up_totp
      end

      def verify_totp
        return redirect_step_up_error(policy_refused: true) unless totp_step_up_allowed?

        credential_ref = params[:credential_ref]
        otp_code = params[:otp_code]
        return head :bad_request unless credential_ref.is_a?(String) && credential_ref.bytesize == 21 &&
          otp_code.is_a?(String)
        return render_step_up_totp(status: :unprocessable_content, invalid_code: true) unless
          /\A[0-9]{6}\z/.match?(otp_code)

        subject = @step_up_ceremony.actor_ref
        proof = ClientAuthApiClient.new.call(
          operation: "step_up_totp_verify", attributes: { sub: subject, credential_ref:, otp_code: },
        )
        return head :service_unavailable if proof.unavailable?
        return render_step_up_totp(
          status: :unprocessable_content,
          invalid_code: true,
        ) unless proof.verified? && proof.claims["result"] == "verified" &&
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

      def rate_limit_unavailable = head :service_unavailable

      def email_step_up_allowed? = @step_up_ceremony.allowed_methods_array.include?("email_otp")

      def totp_step_up_allowed? = @step_up_ceremony.allowed_methods_array.include?("totp")

      def step_up_contact_ref?(contact_ref) = contact_ref.is_a?(String) && contact_ref.bytesize == 21

      def render_step_up_totp(status: :ok, invalid_code: false)
        proof = ClientAuthApiClient.new.call(
          operation: "step_up_totp_choices", attributes: { sub: @step_up_ceremony.actor_ref },
        )
        return head :service_unavailable if proof.unavailable?
        return head :forbidden unless proof.verified? && proof.claims["result"] == "available" &&
          proof.claims["sub"] == @step_up_ceremony.actor_ref && proof.claims["choices"].present?

        render "auth/shared/step_up_totp", layout: false, status:,
                                           locals: { choices: proof.claims.fetch("choices"), invalid_code: }
      end

      def render_step_up_email_code(contact_ref:, status: :ok, invalid_code: false, resend_wait: false,
                                    resend_limit_reached: false)
        render "auth/shared/step_up_email", layout: false, status:,
                                            locals: {
                                              choices: nil,
                                              contact_ref:,
                                              invalid_code:,
                                              resend_wait:,
                                              resend_limit_reached:,
                                            }
      end
    end
  end
end
