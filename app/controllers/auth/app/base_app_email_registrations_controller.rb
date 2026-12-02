# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailRegistrationsController < ::ApplicationController
      include ::AuthAppSignFlowBinding
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest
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
        scope: "auth_app_sign_up_email", name: "ip_burst", only: %i(create update),
      )
      before_action :verify_email_turnstile_before_destination_limit, only: :create
      rate_limit(
        to: RateLimitProfiles.email_address_submit.to, within: RateLimitProfiles.email_address_submit.within,
        by: -> { "sign_up_email_addr:#{IdentifierBlindIndex.bidx_for_email(otp_destination, realm: "app")}" },
        if: -> { @turnstile_verified_action.present? && otp_destination.present? }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.email_address_submit.retry_after) },
        scope: "auth_app_sign_up_email", name: "email_sustained", only: :create,
      )

      rescue_from BaseAppEmailRegistrationOtpOperation::Refused, ActiveRecord::RecordNotFound,
                  BaseAuthAdmissionCoordinator::Denied, ArgumentError, with: :refuse
      rescue_from EmailCeremonyOtp::ResendLimitReached, with: :resend_limit_reached
      rescue_from EmailCeremonyOtp::ResendCoolingDown, with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  BaseAppEmailRegistrationOtpOperation::DeliveryUnavailable, RateLimit::CounterUnavailable,
                  KeyError,
                  with: :unavailable

      public

      def show
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        return render_app_sign_in_ended unless current_contact_flow(@admission_binding, ClientSignUpFlow.database_now)

        render :show, layout: false
      end

      def new
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        return render_app_sign_in_ended if contact_start_blocked?
        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_up").available?

        render :new, layout: false
      end

      def create
        return resend_contact_code if request.path == auth_app_sign_up_requirements_email_otp_path
        return render_app_sign_in_ended if contact_start_blocked?

        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_up").available?
        return refuse unless params[:confirm_policy] == "1" && !registration_in_progress?
        return unless verify_email_turnstile!("signup_email_start")

        start_email_registration
      end

      def update
        unless current_contact_flow(@admission_binding, ClientSignUpFlow.database_now, read_only: true)
          return with_contact_flow { render_app_sign_in_ended }
        end
        return unless verify_email_turnstile!("signup_email_otp")

        with_contact_flow do |flow|
          state = otp_state
          proved_at = registration_otp.verify(
            transaction_ref: state.fetch("otp_ref"), destination: state.fetch("email"), code: params.expect(:otp_code),
          )
          flow.verify_sign_up_contact!
          session[SESSION_KEY] = state.merge("phase" => "email_verified", "proved_at" => proved_at.to_i)
          redirect_to(auth_app_sign_up_requirements_email_birthdate_path(sign_flow_query(flow)), status: :see_other)
        rescue BaseAppEmailRegistrationOtpOperation::Refused
          refuse
        end
      end

      private

      def start_email_registration
        nonce = SecureRandom.urlsafe_base64(32)
        destination = otp_destination
        flow = nil
        transaction =
          registration_otp.issue(destination:) do |binding, ceremony, now|
            if binding.sign_method_started?
              render_app_sign_in_ended
              next false
            end

            flow = binding.claim_contact_sign_up!(
              method: "email", nonce_digest: Digest::SHA256.hexdigest(nonce),
              now:, expires_at: [binding.curfew_at, ceremony.expires_at].min,
            )
            true
          end

        return unless transaction

        session[LOCATOR_KEY] = nonce
        session[SESSION_KEY] = {
          "phase" => "email_otp",
          "sid_digest" => @auth_session.sid_digest,
          "otp_ref" => transaction.transaction_id,
          "email" => destination,
        }
        redirect_to(auth_app_sign_up_requirements_email_otp_path(sign_flow_query(flow)), status: :see_other)
      rescue BaseAppEmailRegistrationOtpOperation::DeliveryUnavailable
        flow.halt_sign_up!
        unavailable
      end

      def contact_start_blocked?
        @admission_binding.sign_method_started? || request.query_parameters.key?("fb")
      end

      def resend_contact_code
        unless current_contact_flow(@admission_binding, ClientSignUpFlow.database_now, read_only: true)
          return with_contact_flow { render_app_sign_in_ended }
        end
        return unless verify_email_turnstile!("signup_email_otp")

        flow = nil
        transaction =
          registration_otp.issue(destination: otp_destination) do |binding, _ceremony, now|
            flow = current_contact_flow(binding, now)
            unless flow
              render_app_sign_in_ended
              next false
            end

            flow.renew_auth_contact_phase!
            true
          end
        return unless transaction

        redirect_to(auth_app_sign_up_requirements_email_otp_path(sign_flow_query(flow)), status: :see_other)
      rescue BaseAppEmailRegistrationOtpOperation::DeliveryUnavailable
        flow.halt_sign_up!
        session.delete(LOCATOR_KEY)
        session.delete(SESSION_KEY)
        unavailable
      end

      def registration_otp = BaseAppEmailRegistrationOtpOperation.new(ceremony: @auth_session)

      def current_contact_flow(binding, now, read_only: sign_flow_read?)
        flow = sign_up_flow_gate(binding, now, method: "email", phase: "contact", read_only:)
        state = otp_state
        flow if flow && state && registration_otp.current?(transaction_ref: state.fetch("otp_ref"), now:)
      end

      def with_contact_flow
        with_live_authentication_admission!(@admission_binding) do |binding, _transaction, _ceremony, now|
          flow = current_contact_flow(binding, now)
          next render_app_sign_in_ended unless flow

          yield flow
        end
      end

      def submitted_otp_verification_code = params[:otp_code]

      def require_signup_admission
        phase_bound = request.query_parameters.key?("fb")
        unless phase_bound || AppSignInPageBindingValue.matches?(session, params[:ceremony])
          return render_app_sign_in_ended
        end

        @auth_session = registration_auth_session
        return render_app_sign_in_ended if !@auth_session && phase_bound && action_name == "show"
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
        return true if @turnstile_verified_action == action

        token = request.request_parameters["cf-turnstile-response"]
        if token.is_a?(String) && token.bytesize.between?(1, 2_048)
          result = Turnstile::VerifierFactory.current.verify_for_ceremony(
            token:, remote_ip: request.remote_ip, mode: :visible, ceremony_id: @auth_session.id.to_s,
            expected_action: action, expected_hostname: request.host, expected_cdata: @turnstile_cdata,
          )
          if result["success"] == true
            @turnstile_verified_action = action
            return true
          end
        end

        @error_message = t("sign.app.registration.email.create.turnstile_validation_failed")
        template = @sign_up_step_query ? "show" : "new"
        render "auth/app/base_app_email_registrations/#{template}", layout: false, status: :unprocessable_content
        false
      end

      def verify_email_turnstile_before_destination_limit
        if request.path == auth_app_sign_up_requirements_email_otp_path
          return render_app_sign_in_ended unless current_contact_flow(
            @admission_binding, ClientSignUpFlow.database_now, read_only: true,
          )

          action = "signup_email_otp"
        else
          return if contact_start_blocked? || params[:confirm_policy] != "1" || registration_in_progress?
          return unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_up").available?

          action = "signup_email_start"
        end
        verify_email_turnstile!(action)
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

        if @sign_up_step_query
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

      def resend_limit_reached
        @error_message = t("otp.resend.limit_reached")
        @new_ceremony_path = auth_app_sign_up_requirements_email_otp_path(@sign_up_step_query)
        render :show, layout: false, status: :unprocessable_content
      end

      def unavailable
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
