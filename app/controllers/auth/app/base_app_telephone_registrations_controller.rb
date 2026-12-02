# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppTelephoneRegistrationsController < ::ApplicationController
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
        by: -> { "sign_up_telephone_ip:#{request.remote_ip}" }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_sign_up_telephone", name: "ip_burst", only: %i(create update),
      )
      before_action :verify_telephone_turnstile_before_destination_limit, only: :create
      rate_limit(
        to: RateLimitProfiles.credential_verify_subject.to, within: RateLimitProfiles.credential_verify_subject.within,
        by: -> { "sign_up_telephone_addr:#{IdentifierBlindIndex.bidx_for_telephone(otp_destination, realm: "app")}" },
        if: -> { @turnstile_verified_action.present? && otp_destination.present? }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.credential_verify_subject.retry_after) },
        scope: "auth_app_sign_up_telephone", name: "telephone_sustained", only: :create,
      )

      rescue_from BaseAppTelephoneRegistrationOtpOperation::Refused, ActiveRecord::RecordNotFound,
                  BaseAuthAdmissionCoordinator::Denied, ArgumentError, with: :refuse
      rescue_from TelephoneCeremonyOtp::ResendLimitReached, with: :resend_limit_reached
      rescue_from TelephoneCeremonyOtp::ResendCoolingDown, with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  BaseAppTelephoneRegistrationOtpOperation::DeliveryUnavailable, RateLimit::CounterUnavailable,
                  KeyError,
                  Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError, with: :unavailable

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
        return resend_contact_code if request.path == auth_app_sign_up_requirements_telephone_otp_path
        return render_app_sign_in_ended if contact_start_blocked?

        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_up").available?
        return refuse unless params[:confirm_policy] == "1" && !registration_in_progress?
        return unless verify_telephone_turnstile!("signup_telephone_start")

        with_live_authentication_admission!(@admission_binding) do |binding, _transaction, ceremony, now|
          next render_app_sign_in_ended if binding.sign_method_started?

          nonce = SecureRandom.urlsafe_base64(32)
          flow = binding.claim_contact_sign_up!(
            method: "telephone", nonce_digest: Digest::SHA256.hexdigest(nonce),
            now:, expires_at: [binding.curfew_at, ceremony.expires_at].min,
          )
          destination = otp_destination
          transaction = registration_otp.issue(destination:)
          session[LOCATOR_KEY] = nonce
          session[SESSION_KEY] = {
            "phase" => "telephone_otp",
            "sid_digest" => ceremony.sid_digest,
            "otp_ref" => transaction.transaction_id,
            "telephone" => destination,
          }
          redirect_to(auth_app_sign_up_requirements_telephone_otp_path(sign_flow_query(flow)), status: :see_other)
        end
      end

      def update
        unless current_contact_flow(@admission_binding, ClientSignUpFlow.database_now, read_only: true)
          return with_contact_flow { render_app_sign_in_ended }
        end
        return unless verify_telephone_turnstile!("signup_telephone_otp")

        with_contact_flow do |flow|
          state = otp_state
          proved_at = registration_otp.verify(
            transaction_ref: state.fetch("otp_ref"), destination: state.fetch("telephone"),
            code: params.expect(:otp_code),
          )
          flow.verify_sign_up_contact!
          session[SESSION_KEY] = state.merge("phase" => "telephone_verified", "proved_at" => proved_at.to_i)
          redirect_to(auth_app_sign_up_requirements_telephone_birthdate_path(sign_flow_query(flow)), status: :see_other)
        rescue BaseAppTelephoneRegistrationOtpOperation::Refused
          refuse
        end
      end

      private

      def contact_start_blocked?
        @admission_binding.sign_method_started? || request.query_parameters.key?("fb")
      end

      def resend_contact_code
        unless current_contact_flow(@admission_binding, ClientSignUpFlow.database_now, read_only: true)
          return with_contact_flow { render_app_sign_in_ended }
        end
        return unless verify_telephone_turnstile!("signup_telephone_otp")

        with_contact_flow do |flow|
          registration_otp.issue(destination: otp_destination)
          flow.renew_auth_contact_phase!
          redirect_to(auth_app_sign_up_requirements_telephone_otp_path(sign_flow_query(flow)), status: :see_other)
        end
      end

      def registration_otp = BaseAppTelephoneRegistrationOtpOperation.new(ceremony: @auth_session)

      def current_contact_flow(binding, now, read_only: sign_flow_read?)
        flow = sign_up_flow_gate(binding, now, method: "telephone", phase: "contact", read_only:)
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

      def verify_telephone_turnstile!(action)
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

        @error_message = t("sign.app.registration.telephone.create.turnstile_validation_failed")
        template = @sign_up_step_query ? "show" : "new"
        render "auth/app/base_app_telephone_registrations/#{template}", layout: false, status: :unprocessable_content
        false
      end

      def verify_telephone_turnstile_before_destination_limit
        if request.path == auth_app_sign_up_requirements_telephone_otp_path
          return render_app_sign_in_ended unless current_contact_flow(
            @admission_binding, ClientSignUpFlow.database_now, read_only: true,
          )

          action = "signup_telephone_otp"
        else
          return if contact_start_blocked? || params[:confirm_policy] != "1" || registration_in_progress?
          return unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_up").available?

          action = "signup_telephone_start"
        end
        verify_telephone_turnstile!(action)
      end

      def registration_in_progress?
        state = session[SESSION_KEY]
        state.is_a?(Hash) && state["sid_digest"] == @auth_session.sid_digest
      end

      def otp_state
        state = session[SESSION_KEY]
        state if registration_in_progress? && state["phase"] == "telephone_otp"
      end

      def otp_destination
        IdentifierBlindIndex.normalize_telephone(otp_state&.fetch("telephone") || params[:telephone])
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
              t("sign.app.registration.telephone.update.invalid_code")
            end
          return render :show, layout: false, status: :unprocessable_content
        end

        render plain: t("sign.app.authentication.operation_unavailable"), status: :unprocessable_content
      end

      def resend_limit_reached
        @error_message = t("otp.resend.limit_reached")
        @new_ceremony_path = auth_app_sign_up_requirements_telephone_otp_path(@sign_up_step_query)
        render :show, layout: false, status: :unprocessable_content
      end

      def unavailable
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
