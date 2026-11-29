# frozen_string_literal: true

module Auth
  module App
    class SettingsPasskeysController < ::ApplicationController
      include ::BrowserNavigationRequest
      include ::RateLimit
      include ::AuthPasskeyBrowserRequestSecurity

      AUTHENTICATION_MODE = :open
      SESSION_KEY = :base_app_settings_passkey_enrollment

      before_action :enrollment_headers
      before_action :load_enrollment, only: :options
      before_action :load_cancellable_enrollment, only: :cancel

      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { request.remote_ip }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_settings_passkey", name: "ip_burst",
      )

      before_action :require_auth_passkey_authenticity_token!, only: %i(options create)

      rescue_from Webauthn::ChallengeStore::ChallengeError, Webauthn::RegistrationVerifier::VerificationError,
                  WebAuthn::Error, JSON::ParserError, ActionController::ParameterMissing, ArgumentError, KeyError,
                  with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  RateLimit::CounterUnavailable, with: :unavailable

      public

      def new
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        reference = params[:attempt_ref]
        unless reference.nil?
          return refuse unless valid_attempt_reference?(reference)

          response.headers["Referrer-Policy"] = "same-origin"
          return render :new, layout: false, locals: { attempt_reference: reference }
        end

        load_enrollment
        render_enrollment unless performed?
      end

      def cancel
        # Cancelling from the admission page happens before an enrollment is bound to this browser.
        return redirect_to_cancelled_completion if @admission_cancel

        OpBaseAppRecord.connected_to(role: :writing) do
          @enrollment_record.discard_for_cancellation!
        end
        session.delete(SESSION_KEY)
        redirect_to_cancelled_completion
      rescue ActiveRecord::RecordNotFound
        session.delete(SESSION_KEY)
        refuse
      end

      def options
        return head :conflict if existing_candidate

        options = Webauthn::RegistrationVerifier.options_for(
          config: passkey_config, user_id: @enrollment.fetch("user_handle"), user_name: "UMAXICA",
          exclude_ids: @enrollment.fetch("excluded_credentials"), surface: :app,
        )
        challenge_id = challenge_store.issue!(challenge: options.challenge, **challenge_binding, durable: true)
        render json: { challenge_id:, options: options.as_json }
      end

      def create
        return admit_enrollment(params[:attempt_ref]) if params.key?(:attempt_ref)

        load_enrollment
        return if performed?

        candidate = existing_candidate || verify_candidate
        return refuse unless candidate

        result = ClientAuthApiClient.new.call(
          operation: "settings_passkey_candidate", attributes: candidate.data,
        )
        return render_enrollment(status: :service_unavailable) if result.unavailable?
        return refuse unless result.verified?

        session.delete(SESSION_KEY)
        continue_to(
          completion_target(result_ref: result.claims.fetch("result_ref"), ri: params[:ri]),
          allow_other_host: true,
        )
      end

      private

      def admit_enrollment(reference)
        return refuse unless valid_attempt_reference?(reference)

        ceremony = SecureRandom.hex(32)
        result = ClientAuthApiClient.new.call(
          operation: "settings_passkey_admission", attributes: { attempt_ref: reference, cer: ceremony },
        )
        return unavailable if result.unavailable?
        return refuse unless result.verified?

        enrollment = result.claims.slice("sub", "user_handle", "excluded_credentials", "deadline")
          .merge("reference" => reference, "ceremony" => ceremony)
        browser_key = SecureRandom.urlsafe_base64(32)
        OpBaseAppRecord.connected_to(role: :writing) do
          ClientSettingsPasskeyEnrollment.create!(
            browser_digest: Digest::SHA256.hexdigest(browser_key),
            payload: JSON.generate(enrollment), expires_at: Time.zone.at(enrollment.fetch("deadline")),
          )
        end
        session[SESSION_KEY] = browser_key
        continue_to(new_auth_app_verification_registration_passkey_path(ri: params[:ri]))
      end

      def continue_to(location, allow_other_host: false)
        return render json: { location: } if request.format.json?

        redirect_to(location, allow_other_host:, status: :see_other)
      end

      def completion_target(**query)
        uri = URI.join(JumpRtSurface.return_origin("BASE_APP"), "/identity/passkey/enrollment/completion")
        uri.query = query.compact.to_query
        uri.to_s
      end

      def valid_attempt_reference?(reference)
        reference.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(reference)
      end

      def render_enrollment(status: :ok)
        # Chromium needs a concrete Origin when posting this form to the same host.
        response.headers["Referrer-Policy"] = "same-origin"
        render :new, layout: false, status:, locals: { candidate_ready: existing_candidate.present? }
      end

      def existing_candidate
        OpBaseAppRecord.connected_to(role: :writing) do
          ClientSettingsPasskeyCandidate.find_by(enrollment: @enrollment_record)
        end
      end

      def verify_candidate
        input = params.expect(:attestation_json)
        return unless input.is_a?(String) && input.bytesize.between?(1, 24_576)

        challenge = challenge_store.consume_app_fapi!(params.expect(:challenge_id), **challenge_binding)
        public_key = nil
        credential =
          Webauthn::RegistrationVerifier.verify!(
            credential_params: JSON.parse(input), challenge:, config: passkey_config, surface: :app,
          ) { |key| public_key = key }
        return unless credential.aal2_aligned? && public_key.present?

        payload = JSON.generate(credential_attributes(credential, public_key))
        OpBaseAppRecord.connected_to(role: :writing) do
          @enrollment_record.with_lock do
            next unless @enrollment_record.expires_at > OpBaseAppRecord.database_now

            existing_candidate || ClientSettingsPasskeyCandidate.create!(enrollment: @enrollment_record, payload:)
          end
        end
      end

      def load_cancellable_enrollment
        reference = params[:attempt_ref]
        if !reference.nil? && session[SESSION_KEY].nil?
          return refuse unless valid_attempt_reference?(reference)

          @admission_cancel = true
          return
        end

        load_enrollment
      end

      def redirect_to_cancelled_completion
        redirect_to(
          completion_target(error: "access_denied", ri: params[:ri]),
          status: :see_other,
          allow_other_host: true,
        )
      end

      def load_enrollment
        browser_key = session[SESSION_KEY]
        unless browser_key.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(browser_key)
          session.delete(SESSION_KEY)
          return refuse
        end

        enrollment =
          OpBaseAppRecord.connected_to(role: :writing) do
            ClientSettingsPasskeyEnrollment.live_at(OpBaseAppRecord.database_now)
              .find_by(browser_digest: Digest::SHA256.hexdigest(browser_key))
          end
        unless enrollment
          session.delete(SESSION_KEY)
          return refuse
        end

        @enrollment_record = enrollment
        @enrollment = enrollment.data
      end

      def passkey_config
        @passkey_config ||= Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(:app))
      end

      def challenge_store = Webauthn::ChallengeStore.new(session)

      def challenge_binding
        {
          purpose: :registration,
          surface: :app,
          rp_id: passkey_config.rp_id,
          origin: passkey_config.origin,
          actor_global_key: @enrollment.fetch("ceremony"),
        }
      end

      def credential_attributes(credential, public_key)
        sub = @enrollment.fetch("sub")
        user_handle = @enrollment.fetch("user_handle")
        signed_record = ClientAuthCredentialRecordJwt.issue(
          sub:, credential_id: credential.webauthn_id, public_key:, user_handle:,
          backup_eligible: credential.backup_eligible, sign_count: credential.sign_count,
        )
        {
          attempt_ref: @enrollment.fetch("reference"),
          sub:,
          cer: @enrollment.fetch("ceremony"),
          cid: credential.webauthn_id,
          cpk: Base64.urlsafe_encode64(public_key.b, padding: false),
          uh: user_handle,
          cnt: credential.sign_count,
          uv: credential.user_verified,
          be: credential.backup_eligible,
          bs: credential.backup_state,
          crd: signed_record,
        }
      end

      def enrollment_headers
        preserve_auth_style_nonce_only
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Referrer-Policy"] = "no-referrer"
        policy = request.content_security_policy.clone
        if action_name == "new"
          policy.script_src(:self)
        else
          policy.script_src(:none)
        end
        policy.form_action(:self, JumpRtSurface.return_origin("BASE_APP"))
        policy.frame_ancestors(:none)
        policy.base_uri(:none)
        request.content_security_policy = policy
      end

      def refuse
        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end

      def unavailable
        render plain: t("sign.app.authentication.operation_unavailable"), status: :service_unavailable
      end
    end
  end
end
