# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailRegistrationPasskeysController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::AuthAppSignFlowBinding
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest
      include ::CommonRedirect
      include ::RateLimit

      AUTHENTICATION_MODE = :open

      before_action :apply_registration_headers

      rescue_from RateLimit::CounterUnavailable, with: :unavailable

      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { request.remote_ip }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_email_birthdate", name: "ip_burst", only: :update,
      )

      public

      def show
        return refuse unless document_navigation_request?
        return refuse if speculative_navigation_request?

        state = session[SESSION_KEY]
        return refuse unless bound_auth_session(state)

        with_registration_step(method: "email", phase: "contact_verified") do
          next refuse_submitted_birthdate if state["phase"] == "awaiting_h2"
          next refuse unless state["phase"] == "email_verified"

          path = auth_app_sign_up_requirements_email_birthdate_path(@sign_up_step_query)
          render :birthdate, layout: false, locals: { birthdate_path: path }
        end
      rescue ArgumentError, KeyError, ActiveRecord::RecordNotFound, BaseAuthAdmissionCoordinator::Denied
        refuse
      end

      def update
        state = session[SESSION_KEY]
        return refuse unless bound_auth_session(state)

        with_registration_step(method: "email", phase: "contact_verified") do |flow, auth_session|
          next refuse unless state["phase"] == "email_verified"

          submit_birthdate(state, flow, auth_session)
        end
      rescue ActionController::ParameterMissing, ArgumentError, KeyError, ActiveRecord::RecordNotFound, BaseAuthAdmissionCoordinator::Denied
        refuse
      end

      private

      def submit_birthdate(state, flow, auth_session)
        birthdate = Date.iso8601(params.expect(:birthdate))
        unless birthdate < Date.current
          path = auth_app_sign_up_requirements_email_birthdate_path(@sign_up_step_query)
          return render :birthdate, layout: false, status: :unprocessable_content,
                                    locals: { birthdate_path: path, birthdate_error: true }
        end

        ceremony = SecureRandom.urlsafe_base64(32)
        fields = BaseAppEmailH1Message.issue(
          email: state.fetch("email"), birthdate:, proved_at: state.fetch("proved_at"), ceremony:,
        )
        target = URI.join(base_origin, "/ceremony/#{ceremony.byteslice(0, 22)}/confirmation")
        target.query = URI.encode_www_form(fields)
        redirect_to_jump_url(target.to_s, strict: true, status: :see_other)
        flow.advance_auth_registration_to_requirements!
        session[SESSION_KEY] =
          { "phase" => "awaiting_h2",
            "method" => "email",
            "sid_digest" => auth_session.sid_digest,
            "ceremony" => ceremony, }
      rescue CommonRedirect::JumpRedirectFailure, JumpRtConfigurationError, BaseAppH3DevelopmentKeys::Unavailable,
             BaseAppH3Envelope::Invalid, JitSecurityJwtRegistry::ConfigurationError
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end

      def base_origin = JumpRtSurface.return_origin("BASE_APP")

      def apply_registration_headers
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Referrer-Policy"] = "same-origin"
        policy = request.content_security_policy.clone
        policy.script_src(:none)
        policy.form_action(
          :self, base_origin, *oidc_cancellation_form_origins("client"),
          Rails.configuration.x.boot_config.fetch(:jump).origin,
        )
        policy.frame_ancestors(:none)
        policy.base_uri(:none)
        request.content_security_policy = policy
      end

      def unavailable
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end

      def refuse_submitted_birthdate
        render plain: t("sign.app.registration.requirements.show.birthdate.already_submitted"), status: :conflict
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end
    end
  end
end
