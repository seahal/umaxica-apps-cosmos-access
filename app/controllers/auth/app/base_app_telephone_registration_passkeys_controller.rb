# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppTelephoneRegistrationPasskeysController < ::ApplicationController
      include ::RegisteredRpFormTargets
      include ::AuthCeremonySidCookie
      include ::BaseAppEmailRegistrationSession
      include ::BrowserNavigationRequest
      include ::RateLimit
      include ::AuthPasskeyBrowserRequestSecurity

      AUTHENTICATION_MODE = :open
      ATTACHMENTS = { "platform" => 1, "cross-platform" => 2 }.freeze
      ZERO_AAGUID = "00000000-0000-0000-0000-000000000000"

      before_action :registration_headers
      rate_limit(
        to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
        by: -> { request.remote_ip }, store: required_rate_limit_store,
        with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
        scope: "auth_app_telephone_passkey", name: "ip_burst", only: %i(create update),
      )
      before_action :require_auth_passkey_authenticity_token!, only: %i(create update)
      before_action :load_registration

      rescue_from BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound,
                  Webauthn::ChallengeStore::ChallengeError, Webauthn::RegistrationVerifier::VerificationError,
                  WebAuthn::Error, JSON::ParserError, ActionController::ParameterMissing, ArgumentError, KeyError,
                  AuthCeremonySession::InvalidTransition,
                  with: :refuse
      rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                  RateLimit::CounterUnavailable, with: :unavailable

      public

      def show
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        render :show, layout: false
      end

      def create
        with_live_authentication_admission!(@admission_binding) do
          options = Webauthn::RegistrationVerifier.options_for(
            config: passkey_config, user_id: @registration.fetch("user_handle"),
            user_name: @registration.fetch("registration_id"), surface: :app,
          )
          challenge_id = challenge_store.issue!(challenge: options.challenge, **challenge_binding, durable: true)
          render json: { challenge_id:, options: options.as_json }
        end
      end

      def update
        challenge =
          with_live_authentication_admission!(@admission_binding) do
            challenge_store.consume_app_fapi!(params.expect(:challenge_id), **challenge_binding)
          end
        input = params.expect(:attestation_json)
        return refuse unless input.is_a?(String) && input.bytesize.between?(1, 24_576)

        public_key = nil
        context =
          Webauthn::RegistrationVerifier.verify!(
            credential_params: JSON.parse(input), challenge:, config: passkey_config, surface: :app,
          ) { |key| public_key = key }
        return refuse unless context.aal2_aligned? && public_key.present?

        result = commit_registration(context, public_key)
        return unavailable if result.unavailable?
        return refuse unless result.verified? && result.claims.fetch("result") == "completed" &&
          result.claims.fetch("sub") == @registration.fetch("registration_id")

        with_live_authentication_admission!(@admission_binding) do
          session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY] = session[BaseFapiAuthAdmission::SESSION_KEY]
          session.delete(SESSION_KEY)
          redirect_to(auth_app_sign_in_path, status: :see_other)
        end
      end

      private

      def load_registration
        @registration = session[SESSION_KEY]
        @ceremony = bound_auth_session(@registration)
        return refuse unless @ceremony && @registration["phase"] == "telephone_passkey"

        refuse unless @registration.fetch("deadline") > @ceremony.class.database_now.to_i
      end

      def commit_registration(context, public_key)
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, ceremony, now|
          unless ceremony.sid_digest == @registration.fetch("sid_digest") &&
              @registration.fetch("deadline") > now.to_i
            raise AuthCeremonySession::InvalidTransition, "telephone registration ceremony unavailable"
          end

          ClientAuthApiClient.new.call(
            operation: "registration_credential", attributes: credential_attributes(context, public_key),
          )
        end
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
          actor_global_key: "#{@ceremony.sid_digest}:#{@registration.fetch("registration_id")}",
        }
      end

      def credential_attributes(context, public_key)
        registration_id = @registration.fetch("registration_id")
        user_handle = @registration.fetch("user_handle")
        record = ClientAuthCredentialRecordJwt.issue(
          sub: registration_id, credential_id: context.webauthn_id, public_key:, user_handle:,
          backup_eligible: context.backup_eligible, sign_count: context.sign_count,
        )
        {
          reg: registration_id,
          sub: registration_id,
          mth: "telephone",
          cer: @registration.fetch("ceremony"),
          browser_digest: @ceremony.sid_digest,
          cid: context.webauthn_id,
          cpk: Base64.urlsafe_encode64(public_key.b, padding: false),
          uh: user_handle,
          cal: ATTACHMENTS.fetch(context.authenticator_attachment, 0),
          cnt: context.sign_count,
          uv: context.user_verified,
          be: context.backup_eligible,
          bs: context.backup_state,
          trn: Array(context.transports),
          aag: context.aaguid || ZERO_AAGUID,
          crd: record,
        }
      end

      def registration_headers
        preserve_auth_style_nonce_only
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Referrer-Policy"] = "same-origin"
        policy = request.content_security_policy.clone
        if action_name == "show"
          policy.script_src(:self)
        else
          policy.script_src(:none)
        end
        policy.form_action(:self, *oidc_cancellation_form_origins("client"), JumpRtSurface.return_origin("BASE_APP"))
        policy.frame_ancestors(:none)
        policy.base_uri(:none)
        request.content_security_policy = policy
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end

      def unavailable
        render plain: t("sign.app.authentication.passkey.registration.unavailable"), status: :service_unavailable
      end
    end
  end
end
