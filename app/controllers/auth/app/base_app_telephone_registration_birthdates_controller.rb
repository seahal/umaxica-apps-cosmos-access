# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppTelephoneRegistrationBirthdatesController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::AuthAppSignFlowBinding
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest

      include ::RateLimit

      AUTHENTICATION_MODE = :open

      before_action :registration_headers
      before_action :load_registration

      rescue_from BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound,
                  ActionController::ParameterMissing, ArgumentError, KeyError, with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished, with: :unavailable

      rescue_from RateLimit::CounterUnavailable, with: :unavailable

      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { request.remote_ip }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_telephone_birthdate", name: "ip_burst", only: :update,
      )

      public

      def show
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        with_registration_step(method: "telephone", phase: "contact_verified") do
          next refuse unless @registration["phase"] == "telephone_verified"

          render "auth/app/base_app_email_registration_passkeys/birthdate", layout: false,
                                                                            locals: { birthdate_path: step_path }
        end
      end

      def update
        ceremony_ref = SecureRandom.urlsafe_base64(32)
        attributes =
          with_registration_step(method: "telephone", phase: "contact_verified") do |_flow, ceremony|
            next refuse unless @registration["phase"] == "telephone_verified"

            registration_start_attributes(ceremony, ceremony_ref)
          end
        return if performed?

        result = ClientAuthApiClient.new.call(operation: "registration_start", attributes:)

        with_registration_step(
          method: "telephone", phase: "contact_verified", halt_on_mismatch: false,
        ) do |flow, ceremony|
          next unavailable if result.unavailable?
          next refuse unless result.verified? && result.claims.fetch("result") == "started"

          flow.advance_auth_registration_to_requirements!
          session[SESSION_KEY] = {
            "phase" => "telephone_passkey",
            "sid_digest" => ceremony.sid_digest,
            "ceremony" => ceremony_ref,
            "registration_id" => result.claims.fetch("registration_id"),
            "user_handle" => result.claims.fetch("user_handle"),
            "deadline" => result.claims.fetch("deadline"),
          }
          redirect_to(auth_app_sign_up_requirements_telephone_passkey_path(sign_flow_query(flow)), status: :see_other)
        end
      end

      private

      def registration_start_attributes(ceremony, ceremony_ref)
        birthdate = Date.iso8601(params.expect(:birthdate))
        unless birthdate < Date.current
          return render "auth/app/base_app_email_registration_passkeys/birthdate",
                        layout: false, status: :unprocessable_content,
                        locals: { birthdate_path: step_path, birthdate_error: true }
        end
        return refuse unless SecurityConsumedJti.consume!(
          purpose: "telephone_registration_start", issuer: JumpRtSurface.issuer_origin("AUTH_APP"),
          jti: ceremony.sid_digest, expires_at: ceremony.expires_at,
        )

        {
          mth: "telephone",
          idf: @registration.fetch("telephone"),
          bdt: birthdate.iso8601,
          prf: @registration.fetch("proved_at"),
          cer: ceremony_ref,
          browser_digest: ceremony.sid_digest,
        }
      end

      def step_path = auth_app_sign_up_requirements_telephone_birthdate_path(@sign_up_step_query)

      def load_registration
        @registration = session[SESSION_KEY]
        @ceremony = bound_auth_session(@registration)
        refuse unless @ceremony
      end

      def registration_headers
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Referrer-Policy"] = "same-origin"
        request.content_security_policy =
          request.content_security_policy.clone.tap do |policy|
            policy.script_src(:none)
            policy.form_action(
              :self, *oidc_cancellation_form_origins("client"),
              JumpRtSurface.return_origin("BASE_APP"),
            )
            policy.frame_ancestors(:none)
            policy.base_uri(:none)
          end
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end

      def unavailable
        render plain: "電話番号登録を利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
