# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailSignInsController < ::ApplicationController
      include ::AuthAppSignFlowBinding
      include ::CommonRedirect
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
      rescue_from EmailCeremonyOtp::ResendLimitReached, with: :resend_limit_reached
      rescue_from EmailCeremonyOtp::ResendCoolingDown, with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  BaseAppEmailSignInOtpOperation::Unavailable, RateLimit::CounterUnavailable, KeyError,
                  Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError, with: :unavailable

      public

      def new
        return refuse unless document_navigation_request? && !speculative_navigation_request?
        return render_app_sign_in_ended unless email_start_allowed?(@admission_binding)

        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_in").available?

        render :new, layout: false
      end

      def edit
        return refuse unless document_navigation_request? && !speculative_navigation_request?
        return render_app_sign_in_ended unless email_flow_gate(@admission_binding, ClientSignInFlow.database_now)

        render :edit, layout: false
      end

      def create
        return resend_email_otp if request.query_parameters.key?("fb")

        return render_app_sign_in_ended unless email_start_allowed?(@admission_binding)
        return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_in").available?
        return unless verify_email_turnstile!("signin_email_start")

        destination = otp_destination
        flow = nil
        sid_digest = nil
        reference =
          otp.issue(destination:) do |binding, ceremony, now|
            flow = start_sign_in_method!(binding, ceremony, now, method: "email", phase: "email_otp")
            sid_digest = ceremony.sid_digest
            true
          end
        session[SIGN_IN_KEY] = { "sid_digest" => sid_digest, "otp_ref" => reference, "email" => destination }
        redirect_to_email_step(flow)
      end

      def update
        unless email_flow_gate(@admission_binding, ClientSignInFlow.database_now, read_only: true)
          return with_email_step { render_app_sign_in_ended }
        end
        return unless verify_email_turnstile!("signin_email_otp")

        attributes =
          with_email_step do
            state = otp_state
            destination = state.fetch("email")
            proof = otp.confirm(
              transaction_ref: state.fetch("otp_ref"), destination:,
              code: params.expect(:otp_code),
            )
            next refuse unless proof

            contact_ref, proved_at = proof
            { email: destination, contact_ref:, prf: proved_at }
          end
        return if performed?

        result = ClientAuthApiClient.new.call(operation: "email_authentication_commit", attributes:)
        with_live_authentication_admission!(@admission_binding) do |binding, _transaction, ceremony, now|
          # The OTP was consumed before dispatch. Recheck the Flow, not OTP deliverability.
          flow = sign_in_flow_gate(binding, now, method: "email", phase: "email_otp", halt_on_mismatch: false)
          next render_app_sign_in_ended unless flow
          next unavailable if result.unavailable?
          next refuse unless result.verified? && result.claims.fetch("result") == "verified"

          flow.complete_sign_in!
          path = authentication_completion_path(
            ceremony, method: "email", subject_ref: result.claims.fetch("sub"),
                      authentication_epoch: result.claims.fetch("authentication_epoch"), session_key: SIGN_IN_KEY,
          )
          redirect_to(path, status: :see_other)
        end
      end

      def destroy
        now = ClientSignInFlow.database_now
        unless email_flow_gate(@admission_binding, now, read_only: true)
          return with_email_step { render_app_sign_in_ended }
        end

        transaction = @admission_binding.authorization_transaction
        preparation = BaseAuthAdmissionCoordinator.prepare_cancellation!(
          transaction:, ceremony_session_ref: @auth_session.id.to_s,
        )
        with_email_step do |flow|
          otp.cancel(transaction_ref: otp_state.fetch("otp_ref"))
          flow.cancel_sign_in!
          @auth_session.reload.cancel!
          issuance = BaseAuthAdmissionCoordinator.commit_cancellation!(transaction:, preparation:)
          delete_auth_ceremony_sid_cookie!
          reset_session
          redirect_to_app_oidc_cancellation(reference: issuance.reference, transaction_ref: transaction.transaction_id)
        end
      end

      private

      def resend_email_otp
        unless email_flow_gate(@admission_binding, ClientSignInFlow.database_now, read_only: true)
          return with_email_step { render_app_sign_in_ended }
        end
        return unless verify_email_turnstile!("signin_email_otp")

        flow = nil
        reference =
          otp.issue(destination: otp_destination) do |binding, _ceremony, now|
            flow = email_flow_gate(binding, now)
            unless flow
              render_app_sign_in_ended
              next false
            end

            flow.renew_auth_phase!("email_otp")
            true
          end
        redirect_to_email_step(flow) if reference
      end

      def email_start_allowed?(binding)
        !binding.sign_method_started? ||
          binding.registration_sign_in_entry?(session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY])
      end

      def with_email_step
        with_live_authentication_admission!(@admission_binding) do |binding, _transaction, _ceremony, now|
          flow = email_flow_gate(binding, now)
          next render_app_sign_in_ended unless flow

          yield flow
        end
      end

      def email_flow_gate(binding, now, read_only: sign_flow_read?)
        envelope = sign_flow_binding
        return unless envelope&.kind == "sign_in"

        scope = binding.sign_in_flows
        scope = scope.lock unless read_only
        flow = scope.find_by(public_id: envelope.flow_public_id)
        return unless flow&.auth_phase_open?(now) && sign_flow_locator_matches?(flow)
        return unless envelope.expires_at == flow.expires_at.to_i

        unless flow.sign_in_primary_pending? && flow.entry_method == "email" &&
            SignFlowBindingCodec.current?(envelope, flow, phase: "email_otp")
          unless read_only
            state = otp_state
            otp.cancel(transaction_ref: state.fetch("otp_ref")) if state
            flow.halt_sign_in!
            session.delete(LOCATOR_KEY)
            session.delete(SIGN_IN_KEY)
          end
          return
        end

        state = otp_state
        return unless state && otp.current?(transaction_ref: state.fetch("otp_ref"), now:)

        @email_step_query = sign_flow_query(flow)
        flow
      end

      def redirect_to_email_step(flow)
        redirect_to(edit_auth_app_sign_in_email_path(sign_flow_query(flow)), status: :see_other)
      end

      def submitted_otp_verification_code = params[:otp_code]

      def require_signin_admission
        @auth_session = registration_auth_session
        return render_app_sign_in_ended unless @auth_session && !@auth_session.authentication_evidence_recorded? &&
          (request.query_parameters.key?("fb") || AppSignInPageBindingValue.matches?(session, params[:ceremony]))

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
        template = @email_step_query ? "edit" : "new"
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
        response.set_header("Referrer-Policy", "no-referrer")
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

        if @email_step_query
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

      def resend_limit_reached
        @error_message = t("otp.resend.limit_reached")
        @new_ceremony_path = auth_app_sign_in_email_path(@email_step_query)
        render :edit, layout: false, status: :unprocessable_content
      end

      def unavailable
        render plain: "認証サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end
    end
  end
end
