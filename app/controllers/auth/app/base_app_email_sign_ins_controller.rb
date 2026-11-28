# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailSignInsController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AppSignInEndedResponse
      include ::AuthCeremonySidCookie
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest
      include ::EmailOtpResponseTiming
      include ::RateLimit
      include ::TurnstilePageProps

      AUTHENTICATION_MODE = :open
      SIGN_IN_KEY = "base_app_email_sign_in"

      before_action :registration_headers
      before_action :require_signin_admission
      around_action :with_otp_issue_response_timing, only: :create
      around_action :with_otp_verification_response_timing, only: :update

      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { "sign_in_email_ip:#{request.remote_ip}" }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_sign_in_email", name: "ip_burst", only: %i(create update),
      )
      rate_limit(
        to: RateLimitProfiles.email_address_submit.to, within: RateLimitProfiles.email_address_submit.within,
        by: -> { "sign_in_email_addr:#{IdentifierBlindIndex.bidx_for_email(otp_destination, realm: "app")}" },
        if: -> { otp_destination.present? }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.email_address_submit.retry_after) },
        scope: "auth_app_sign_in_email", name: "email_sustained", only: :create,
      )

      rescue_from BaseAppEmailSignInOtpOperation::Refused, ActiveRecord::RecordNotFound,
                  BaseAuthAdmissionCoordinator::Denied, AuthCeremonySession::InvalidTransition,
                  ActionController::ParameterMissing, ArgumentError, with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  BaseAppEmailSignInOtpOperation::Unavailable, RateLimit::CounterUnavailable, KeyError,
                  Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError, with: :unavailable

      public

      def new
        return refuse unless document_navigation_request? && !speculative_navigation_request?
        return redirect_to(
          edit_auth_app_sign_in_email_path(AppSignInPageBindingValue.parameters(session)),
          status: :see_other,
        ) if otp_state
        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_in").available?

        render :new, layout: false
      end

      def edit
        return refuse unless document_navigation_request? && !speculative_navigation_request?
        return render_app_sign_in_ended unless otp_state

        render :edit, layout: false
      end

      def create
        return unavailable unless otp_state || SignEntryAvailabilityResolver.call(
          surface: "app",
          flow: "sign_in",
        ).available?

        return unless verify_email_turnstile!(otp_state ? "signin_email_otp" : "signin_email_start")

        destination = otp_destination
        reference = otp.issue(destination:)
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, ceremony, _now|
          session[SIGN_IN_KEY] =
            { "sid_digest" => ceremony.sid_digest, "otp_ref" => reference, "email" => destination }
          redirect_to(
            edit_auth_app_sign_in_email_path(AppSignInPageBindingValue.parameters(session)), status: :see_other,
          )
        end
      end

      def update
        state = otp_state
        return refuse unless state
        return unless verify_email_turnstile!("signin_email_otp")

        destination = state.fetch("email")
        proof = otp.confirm(transaction_ref: state.fetch("otp_ref"), destination:, code: params.expect(:otp_code))
        return refuse unless proof

        contact_ref, proved_at = proof
        result = ClientAuthApiClient.new.call(
          operation: "email_authentication_commit", attributes: { email: destination, contact_ref:, prf: proved_at },
        )
        return unavailable if result.unavailable?
        return refuse unless result.verified? && result.claims.fetch("result") == "verified"

        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, ceremony, _now|
          ceremony.record_authentication_evidence!(
            method: "email", subject_ref: result.claims.fetch("sub"),
            authentication_epoch: result.claims.fetch("authentication_epoch"),
          )
          session.delete(SIGN_IN_KEY)
          redirect_to(auth_app_sign_oidc_handoff_path, status: :see_other)
        end
      end

      def destroy
        state = otp_state
        otp.cancel(transaction_ref: state.fetch("otp_ref")) if state
        with_live_authentication_admission!(@admission_binding) do
          session.delete(SIGN_IN_KEY)
          redirect_to(
            new_auth_app_sign_in_email_path(AppSignInPageBindingValue.parameters(session)), status: :see_other,
          )
        end
      end

      private

      def submitted_otp_verification_code = params[:otp_code]

      def require_signin_admission
        @auth_session = registration_auth_session
        return render_app_sign_in_ended unless @auth_session && !@auth_session.authentication_evidence_recorded? &&
          AppSignInPageBindingValue.matches?(session, params[:ceremony])

        binding = BaseAuthAdmissionCoordinator.find_admission_binding!(
          surface: "app", reference: session[BaseFapiAuthAdmission::SESSION_KEY],
        )
        @admission_binding = binding
        return refuse unless AuthEntryIntentResolver.allows?(
          binding, target: "sign_in",
                   registration_sign_in_ref: session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY],
        )

        @turnstile_cdata = Digest::SHA256.hexdigest(@auth_session.authorization_transaction_ref)
        @turnstile_site_key = turnstile_visible_props.fetch(:site_key)
      end

      def verify_email_turnstile!(action)
        token = request.request_parameters["cf-turnstile-response"]
        if token.is_a?(String) && token.bytesize.between?(1, 2_048)
          result = Turnstile::VerifierFactory.current.verify_for_ceremony(
            token:, remote_ip: request.remote_ip, mode: :visible, ceremony_id: @auth_session.id.to_s,
            expected_action: action, expected_hostname: request.host, expected_cdata: @turnstile_cdata,
          )
          return true if result["success"] == true
        end

        @error_message = t("sign.app.authentication.email.create.turnstile_validation_failed")
        template = otp_state ? "edit" : "new"
        render "auth/app/base_app_email_sign_ins/#{template}", layout: false, status: :unprocessable_content
        false
      end

      def otp = BaseAppEmailSignInOtpOperation.new(ceremony: @auth_session)

      def otp_state
        state = session[SIGN_IN_KEY]
        state if state.is_a?(Hash) && state["sid_digest"] == @auth_session.sid_digest
      end

      def otp_destination
        IdentifierBlindIndex.normalize_email(otp_state&.fetch("email") || params[:email])
      end

      def registration_headers
        response.set_header("Cache-Control", "private, no-store")
        response.set_header("Referrer-Policy", "same-origin")
        request.content_security_policy =
          request.content_security_policy.clone.tap do |policy|
            policy.script_src("https://challenges.cloudflare.com")
            policy.frame_ancestors(:none)
            policy.base_uri(:none)
            policy.form_action(
              :self, *oidc_cancellation_form_origins("client"),
              JumpRtSurface.return_origin("BASE_APP"),
            )
          end
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        if @auth_session && otp_state
          @error_message =
            if action_name == "create"
              t("otp.resend.too_soon")
            else
              t("sign.app.registration.email.update.invalid_code")
            end
          return render :edit, layout: false, status: :unprocessable_content
        end

        render plain: t("sign.app.authentication.operation_unavailable"), status: :unprocessable_content
      end

      def unavailable
        render plain: "認証サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
