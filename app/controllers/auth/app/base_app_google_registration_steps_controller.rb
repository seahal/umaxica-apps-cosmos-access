# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppGoogleRegistrationStepsController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest
      include ::CommonRedirect
      include ::RateLimit
      include ::TurnstilePageProps

      AUTHENTICATION_MODE = :open

      before_action :registration_headers
      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { request.remote_ip }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_sign_up_social", name: "ip_burst", only: %i(update destroy),
      )
      before_action :load_bound_candidate

      rescue_from IdentitySocialCeremonyContract::Error, BaseAuthAdmissionCoordinator::Denied,
                  ActiveRecord::RecordNotFound, ActionController::ParameterMissing, ArgumentError, KeyError,
                  with: :refuse
      rescue_from CommonRedirect::JumpRedirectFailure, JumpRtConfigurationError, BaseAppH3DevelopmentKeys::Unavailable,
                  BaseAppH3Envelope::Invalid, JitSecurityJwtRegistry::ConfigurationError,
                  ActiveRecord::ConnectionNotEstablished, RateLimit::CounterUnavailable, with: :unavailable

      public

      def show
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        with_live_authentication_admission!(@admission_binding) do
          render stage, layout: false, locals: {
            step_path: step_path(stage), provider_label: provider.capitalize, turnstile_action: confirmation_action,
          }
        end
      end

      def update
        return confirm_registration if stage == :confirmation

        submit_birthdate
      end

      def destroy
        with_live_authentication_admission!(@admission_binding) do
          IdentitySocialCeremonyCandidateStore.consume!(@candidate.ref)
          session.delete(SESSION_KEY)
          redirect_to(auth_app_sign_up_path, status: :see_other)
        end
      end

      private

      def stage = request.path_parameters.fetch(:google_stage)

      def provider = request.path_parameters.fetch(:registration_provider, "google")

      def phase(step) = "#{provider}_#{step}"

      def confirmation_action = "signup_#{provider}_confirm"

      def step_path(step)
        public_send("auth_app_sign_up_check_#{provider}_#{step}_path")
      end

      def load_bound_candidate
        @registration = session[SESSION_KEY]
        return refuse unless @registration.is_a?(Hash) && @registration["phase"] == phase(stage) &&
          @registration["method"] == provider

        @auth_session = bound_auth_session(@registration)
        return refuse unless @auth_session

        @candidate = IdentitySocialCeremonyCandidateStore.fetch!(@registration.fetch("candidate_ref"))
        return refuse unless @candidate.surface == "app" && @candidate.provider == provider &&
          @candidate.operation == "signup" && @candidate.session_ref == @auth_session.sid_digest &&
          @candidate.transaction_id == @auth_session.authorization_transaction_ref

        @turnstile_cdata = Digest::SHA256.hexdigest(@candidate.ref)
        @turnstile_site_key = turnstile_visible_props.fetch(:site_key) if stage == :confirmation
      end

      def confirm_registration
        return refuse unless params[:confirm_new_social_identity] == "1" && valid_turnstile?

        with_live_authentication_admission!(@admission_binding) do
          session[SESSION_KEY] = @registration.merge("phase" => phase(:birthdate))
          redirect_to(step_path(:birthdate), status: :see_other)
        end
      end

      def valid_turnstile?
        token = request.request_parameters["cf-turnstile-response"]
        return false unless token.is_a?(String) && token.bytesize.between?(1, 2_048)

        Turnstile::VerifierFactory.current.verify_for_ceremony(
          token:, remote_ip: request.remote_ip, mode: :visible, ceremony_id: @auth_session.id.to_s,
          expected_action: confirmation_action, expected_hostname: request.host, expected_cdata: @turnstile_cdata,
        )["success"] == true
      end

      def submit_birthdate
        birthdate = Date.iso8601(params.expect(:birthdate))
        return refuse unless birthdate < Date.current

        ceremony = SecureRandom.urlsafe_base64(32)
        fields = BaseAppEmailH1Message.issue_social(
          provider:,
          principal: @candidate.callback_result.principal, birthdate:, ceremony:,
        )
        target = URI.join(base_origin, "/ceremony_bindings/#{ceremony.byteslice(0, 22)}/confirmation")
        target.query = URI.encode_www_form(fields)
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, auth_session, _now|
          IdentitySocialCeremonyCandidateStore.consume!(@candidate.ref)
          redirect_to_jump_url(target.to_s, strict: true, status: :see_other)
          session[SESSION_KEY] = {
            "phase" => "awaiting_h2",
            "method" => provider,
            "sid_digest" => auth_session.sid_digest,
            "ceremony" => ceremony,
          }
        end
      end

      def base_origin = JumpRtSurface.return_origin("BASE_APP")

      def registration_headers
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Referrer-Policy"] = "same-origin"
        policy = request.content_security_policy.clone
        script_source = (stage == :confirmation) ? "https://challenges.cloudflare.com" : :none
        policy.script_src(script_source)
        policy.frame_ancestors(:none)
        policy.base_uri(:none)
        # The Base answer returns through Jump and Auth to Visa /oidc/result; browsers apply form-action
        # to every redirect after the birthdate submission, so each origin in that chain is listed.
        policy.form_action(
          :self, base_origin, Rails.configuration.x.boot_config.fetch(:jump).origin,
          *oidc_cancellation_form_origins("client"),
        )
        request.content_security_policy = policy
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end

      def unavailable
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
