# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailRegistrationPasskeysController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest
      include ::CommonRedirect

      AUTHENTICATION_MODE = :open

      before_action :apply_registration_headers

      public

      def show
        return refuse unless document_navigation_request?
        return refuse if speculative_navigation_request?

        state = session[SESSION_KEY]
        return refuse unless bound_auth_session(state) && state["phase"] == "email_verified"

        render :birthdate, layout: false
      rescue ArgumentError, KeyError, ActiveRecord::RecordNotFound, BaseAuthAdmissionCoordinator::Denied
        refuse
      end

      def update
        state = session[SESSION_KEY]
        return refuse unless bound_auth_session(state) && state["phase"] == "email_verified"

        submit_birthdate(state)
      rescue ActionController::ParameterMissing, ArgumentError, KeyError, ActiveRecord::RecordNotFound, BaseAuthAdmissionCoordinator::Denied
        refuse
      end

      private

      def submit_birthdate(state)
        birthdate = Date.iso8601(params.expect(:birthdate))
        return refuse unless birthdate < Date.current

        ceremony = SecureRandom.urlsafe_base64(32)
        fields = BaseAppEmailH1Message.issue(
          email: state.fetch("email"), birthdate:, proved_at: state.fetch("proved_at"), ceremony:,
        )
        target = URI.join(base_origin, "/ceremony_bindings/#{ceremony.byteslice(0, 22)}/confirmation")
        target.query = URI.encode_www_form(fields)
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, auth_session, _now|
          redirect_to_jump_url(target.to_s, strict: true, status: :see_other)
          session[SESSION_KEY] =
            { "phase" => "awaiting_h2", "sid_digest" => auth_session.sid_digest, "ceremony" => ceremony }
        end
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

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end
    end
  end
end
