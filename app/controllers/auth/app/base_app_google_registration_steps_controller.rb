# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppGoogleRegistrationStepsController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::AuthAppSignFlowBinding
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
        scope: "auth_app_sign_up_social", name: "ip_burst", only: :update,
      )
      before_action :load_bound_registration

      rescue_from IdentitySocialCeremonyContract::Error, BaseAuthAdmissionCoordinator::Denied,
                  ActiveRecord::RecordNotFound, ActionController::ParameterMissing, ArgumentError, KeyError,
                  with: :refuse
      rescue_from CommonRedirect::JumpRedirectFailure, JumpRtConfigurationError, BaseAppH3DevelopmentKeys::Unavailable,
                  BaseAppH3Envelope::Invalid, JitSecurityJwtRegistry::ConfigurationError,
                  ActiveRecord::ConnectionNotEstablished, RateLimit::CounterUnavailable, with: :unavailable

      public

      def show
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        with_registration_step(method: provider, phase: flow_phase) do |flow|
          next refuse unless load_candidate

          render stage, layout: false, locals: {
            step_path: step_path(
              stage,
              sign_flow_query(flow),
            ),
            provider_label: provider.capitalize,
            turnstile_action: confirmation_action,
          }
        end
      end

      def update
        unless sign_up_flow_gate(
          @admission_binding, ClientSignUpFlow.database_now, method: provider, phase: flow_phase, read_only: true,
        )
          return with_registration_step(method: provider, phase: flow_phase) { refuse }
        end

        return refuse unless load_candidate
        return confirm_registration if stage == :confirmation

        submit_birthdate
      end

      private

      def stage
        case request.path_parameters.fetch(:google_stage)
        when :confirmation, "confirmation" then :confirmation
        when :birthdate, "birthdate" then :birthdate
        else raise ArgumentError, "unsupported registration stage"
        end
      end

      def provider = request.path_parameters.fetch(:registration_provider, "google")

      def phase(step) = "#{provider}_#{step}"

      def confirmation_action = "signup_#{provider}_confirm"

      def flow_phase
        case stage
        when :confirmation then "social_callback"
        when :birthdate then "contact_verified"
        else raise ArgumentError, "unsupported registration stage"
        end
      end

      def step_path(step, query)
        case [provider, step]
        when ["google", :confirmation] then auth_app_sign_up_requirements_google_confirmation_path(query)
        when ["google", :birthdate] then auth_app_sign_up_requirements_google_birthdate_path(query)
        when ["apple", :confirmation] then auth_app_sign_up_requirements_apple_confirmation_path(query)
        when ["apple", :birthdate] then auth_app_sign_up_requirements_apple_birthdate_path(query)
        else raise ArgumentError, "unsupported registration step"
        end
      end

      def load_bound_registration
        @registration = session[SESSION_KEY]
        return refuse unless @registration.is_a?(Hash) && @registration["method"] == provider

        @auth_session = bound_auth_session(@registration)
        refuse unless @auth_session
      end

      def load_candidate
        return false unless @registration["phase"] == phase(stage)

        @candidate = IdentitySocialCeremonyCandidateStore.fetch!(@registration.fetch("candidate_ref"))
        return false unless @candidate.surface == "app" && @candidate.provider == provider &&
          @candidate.operation == "signup" && @candidate.actor_ref == @auth_session.sid_digest &&
          @candidate.session_ref == @auth_session.sid_digest &&
          @candidate.transaction_id == @auth_session.authorization_transaction_ref

        if stage == :confirmation
          @turnstile_cdata = Digest::SHA256.hexdigest(@candidate.ref)
          @turnstile_site_key = turnstile_visible_props.fetch(:site_key)
        end
        true
      end

      def confirm_registration
        return refuse unless params[:confirm_new_social_identity] == "1" && valid_turnstile?

        with_registration_step(method: provider, phase: flow_phase, halt_on_mismatch: false) do |flow|
          flow.verify_sign_up_contact!
          session[SESSION_KEY] = @registration.merge("phase" => phase(:birthdate))
          redirect_to(step_path(:birthdate, sign_flow_query(flow)), status: :see_other)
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
        target = URI.join(base_origin, "/ceremony/#{ceremony.byteslice(0, 22)}/confirmation")
        target.query = URI.encode_www_form(fields)
        with_registration_step(method: provider, phase: flow_phase, halt_on_mismatch: false) do |flow|
          flow.advance_auth_registration_to_requirements!
          IdentitySocialCeremonyCandidateStore.consume!(@candidate.ref)
          redirect_to_jump_url(target.to_s, strict: true, status: :see_other)
          session[SESSION_KEY] = {
            "phase" => "awaiting_h2",
            "method" => provider,
            "sid_digest" => @auth_session.sid_digest,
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
