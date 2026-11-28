# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailRegistrationsController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::BaseAppEmailRegistrationSession
      include ::EmailOtpResponseTiming
      include ::RateLimit
      include ::TurnstilePageProps

      AUTHENTICATION_MODE = :open

      before_action :registration_headers
      before_action :require_signup_admission
      around_action :with_otp_issue_response_timing, only: :create
      around_action :with_otp_verification_response_timing, only: :update

      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { "sign_up_email_ip:#{request.remote_ip}" }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_sign_up_email", name: "ip_burst", only: :create,
      )
      rate_limit(
        to: RateLimitProfiles.email_address_submit.to, within: RateLimitProfiles.email_address_submit.within,
        by: -> { "sign_up_email_addr:#{IdentifierBlindIndex.bidx_for_email(otp_destination, realm: "app")}" },
        if: -> { otp_destination.present? }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.email_address_submit.retry_after) },
        scope: "auth_app_sign_up_email", name: "email_sustained", only: :create,
      )

      rescue_from BaseAppEmailRegistrationOtpOperation::Refused, ActiveRecord::RecordNotFound,
                  BaseAuthAdmissionCoordinator::Denied, ArgumentError, with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  BaseAppEmailRegistrationOtpOperation::DeliveryUnavailable, RateLimit::CounterUnavailable, KeyError,
                  with: :unavailable

      public

      def show
        return refuse unless otp_state

        render :show, layout: false
      end

      def new
        return redirect_to(auth_app_sign_up_requirements_email_otp_path, status: :see_other) if otp_state
        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_up").available?

        return refuse if registration_in_progress?

        render "auth/app/base_app_email_registrations/new", layout: false
      end

      def create
        return unavailable unless otp_state || SignEntryAvailabilityResolver.call(
          surface: "app",
          flow: "sign_up",
        ).available?

        resending = otp_state.present?
        return refuse if (registration_in_progress? && !resending) || (!resending && params[:confirm_policy] != "1")

        return unless verify_email_turnstile!(resending ? "signup_email_otp" : "signup_email_start")

        destination = otp_destination
        transaction = BaseAppEmailRegistrationOtpOperation.new(ceremony: @auth_session).issue(destination:)
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, ceremony, _now|
          unless resending
            session[SESSION_KEY] = {
              "phase" => "email_otp",
              "sid_digest" => ceremony.sid_digest,
              "otp_ref" => transaction.transaction_id,
              "email" => destination,
            }
          end
          redirect_to(auth_app_sign_up_requirements_email_otp_path, status: :see_other)
        end
      end

      def update
        state = otp_state
        return refuse unless state
        return unless verify_email_turnstile!("signup_email_otp")

        proved_at = BaseAppEmailRegistrationOtpOperation.new(ceremony: @auth_session).verify(
          transaction_ref: state.fetch("otp_ref"), destination: state.fetch("email"), code: params.expect(:otp_code),
        )
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, _ceremony, _now|
          session[SESSION_KEY] =
            state.except("otp_ref").merge("phase" => "email_verified", "proved_at" => proved_at.to_i)
          redirect_to(auth_app_sign_up_requirements_email_birthdate_path, status: :see_other)
        end
      end

      private

      def submitted_otp_verification_code = params[:otp_code]

      def require_signup_admission
        @auth_session = registration_auth_session
        return refuse unless @auth_session

        binding = BaseAuthAdmissionCoordinator.find_admission_binding!(
          surface: "app", reference: session[BaseFapiAuthAdmission::SESSION_KEY],
        )
        @admission_binding = binding
        return refuse unless AuthEntryIntentResolver.allows?(binding, target: "sign_up")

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

        @error_message = t("sign.app.registration.email.create.turnstile_validation_failed")
        template = otp_state ? "show" : "new"
        render "auth/app/base_app_email_registrations/#{template}", layout: false, status: :unprocessable_content
        false
      end

      def registration_in_progress?
        state = session[SESSION_KEY]
        state.is_a?(Hash) && state["sid_digest"] == @auth_session.sid_digest
      end

      def otp_state
        state = session[SESSION_KEY]
        state if registration_in_progress? && state["phase"] == "email_otp"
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
          return render :show, layout: false, status: :unprocessable_content
        end

        render plain: t("sign.app.authentication.operation_unavailable"), status: :unprocessable_content
      end

      def unavailable
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
