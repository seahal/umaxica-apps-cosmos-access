# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      module In
        class PasskeysController < ::ApplicationController
          include ::RegisteredRpFormTargets
          include ::AuthAppSignFlowBinding
          include ::AppSignInEndedResponse
          include ::AuthAdmissionCurfewGate
          include ::AuthCeremonySidCookie
          include ::AuthPasskeyBrowserRequestSecurity
          include ::BrowserNavigationRequest
          include ::DefaultNoStore
          include ::FqdnAvailabilityGate
          include ::RateLimit
          include ::TurnstilePageProps

          AUTHENTICATION_MODE = :open
          PASSKEY_TURNSTILE_ACTION = "signin_passkey"
          TURNSTILE_SCRIPT_ORIGIN = "https://challenges.cloudflare.com"
          MAX_ASSERTION_JSON_BYTES = ClientAuthPasskeyAuthenticator::MAX_ASSERTION_BYTES

          before_action :apply_passkey_security_headers
          rescue_from RateLimit::CounterUnavailable, with: :render_auth_backend_unavailable

          rate_limit(
            to: 300,
            within: 1.minute,
            by: -> { passkey_rate_limit_key },
            scope: "auth_app_default_web",
            name: "default_web",
            store: required_rate_limit_store,
            with: -> { render_rate_limited(retry_after: 60) },
          )
          ensure_fqdn_gate_first!
          prepend_before_action :apply_default_no_store

          public

          def new
            return render_invalid unless passkey_navigation?
            return render_app_sign_in_ended unless current_passkey_page?

            admission = current_fapi_admission
            unless usable_passkey_admission?(admission)
              return (passkey_realm == :app) ? render_app_sign_in_ended : render_invalid
            end

            if passkey_realm == :app && !SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_in").available?
              return render_auth_backend_unavailable
            end

            response.headers["Referrer-Policy"] = "same-origin"
            if passkey_realm == :org
              render "auth/org/sign/in/passkeys/new", locals: { presenter: org_passkey_presenter }
            else
              presenter = PasskeyPresenter.new(
                view_context:, ceremony: AppSignInPageBindingValue.parameters(session),
                identifier: "", identifier_error: false,
                turnstile_site_key: turnstile_stealth_props.fetch(:site_key),
                turnstile_action: PASSKEY_TURNSTILE_ACTION, turnstile_cdata: passkey_turnstile_cdata(admission),
              )
              render "auth/app/sign/in/passkeys/new", locals: { presenter: }
            end
          rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError
            (passkey_realm == :app) ? render_app_sign_in_ended : render_invalid
          end

          private

          def current_passkey_page?
            passkey_realm == :org || AppSignInPageBindingValue.matches?(session, params[:ceremony])
          end

          def usable_passkey_admission?(binding)
            return false unless binding && passkey_admission_intent?(binding)
            return true if passkey_realm == :org
            return false if binding.sign_method_started? &&
              !binding.registration_sign_in_entry?(session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY])

            ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id).status_id ==
              AuthCeremonySession::STATUS_ADMITTED
          end

          # Binds the stealth token to the admitted authorization transaction, as the Secret form does.
          def passkey_turnstile_cdata(binding)
            Digest::SHA256.hexdigest(binding.authorization_transaction.transaction_id)
          end

          def passkey_realm = controller_path.start_with?("auth/org/") ? :org : :app

          def passkey_rate_limit_key
            return request.remote_ip if passkey_realm == :app

            "org:#{request.remote_ip}"
          end

          def auth_session_model
            (passkey_realm == :org) ? OperatorAuthCeremonySession : ClientAuthCeremonySession
          end

          def passkey_navigation?
            document_navigation_request? && !speculative_navigation_request?
          end

          def passkey_script? = action_name == "new"

          def provider_form_origins = []

          def apply_passkey_security_headers
            preserve_auth_style_nonce_only
            response.headers["Cache-Control"] = "private, no-store"
            response.headers["Referrer-Policy"] = "no-referrer"
            policy = request.content_security_policy.clone
            if passkey_script? && passkey_realm == :app
              policy.script_src(:self, TURNSTILE_SCRIPT_ORIGIN)
            elsif passkey_script?
              policy.script_src(:self)
            else
              policy.script_src(:none)
            end
            policy.frame_ancestors(:none)
            policy.base_uri(:none)
            if action_name.in?(%w(new show))
              # Chromium applies form-action to redirects from the explicit cancellation POST.
              resource = (passkey_realm == :org) ? "operator" : "client"
              base_surface = ClientAuthCredentialRecordJwt::BASE_SURFACES.fetch(passkey_realm)
              policy.form_action(
                :self, *oidc_cancellation_form_origins(resource),
                JumpRtSurface.return_origin(base_surface), *provider_form_origins,
              )
            else
              policy.form_action(:self)
            end
            request.content_security_policy = policy
          end

          def current_fapi_admission(enforce_curfew: true)
            reference = session[BaseFapiAuthAdmission::SESSION_KEY]
            unless reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)
              yield :admission_reference_missing if block_given?
              return
            end

            binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: passkey_realm.to_s, reference:)
            unless binding.purpose == "authentication_handoff" && binding.redeemed?
              yield :admission_inactive if block_given?
              return
            end
            unless current_session_is_admitted_binding?(binding)
              yield(admitted_binding_refusal(binding)) if block_given?
              return
            end

            require_live_authentication_admission!(binding) if enforce_curfew

            binding
          end

          def sign_entry_exit_admission(enforce_curfew: true)
            reason = :admission_unavailable
            binding = current_fapi_admission(enforce_curfew:) { |refusal| reason = refusal }
            refuse_sign_entry_exit(reason) unless binding
            binding
          end

          # The ceremony cookie carries the admitted ceremony's expiry, so after the curfew the browser
          # stops sending it. Report that as an expiry rather than as a missing cookie.
          def admitted_binding_refusal(binding)
            raw_sid = read_auth_ceremony_sid_cookie
            if raw_sid.present? && !admitted_auth_session_cookie_matches_for_realm?(binding, raw_sid)
              return :ceremony_binding_mismatch
            end

            return :expired_admission unless AdmissionCurfewValue.for(binding).within?
            return :ceremony_cookie_missing if raw_sid.blank?

            :ceremony_binding_mismatch
          end

          def refuse_sign_entry_exit(reason, ended: false)
            Rails.logger.info(
              JitLogEvent.format("auth.sign_entry_exit.refused", controller: controller_path, reason:),
            )
            return render_app_sign_in_expired if reason.to_s == "expired_admission"

            ended ? render_app_sign_in_ended : render_invalid
          end

          def passkey_admission_intent?(binding)
            return true unless passkey_realm == :app

            AuthEntryIntentResolver.allows?(
              binding, target: "sign_in",
                       registration_sign_in_ref: session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY],
            )
          end

          def admission_intent(binding)
            AuthEntryIntentResolver.call(
              prompt: binding.authorization_transaction.oidc_prompt,
              entry_intent: binding.entry_intent,
            )
          end

          def issue_challenge!(binding, selected_identity_key: nil)
            with_live_authentication_admission!(binding) do |locked_binding, _transaction, ceremony, now|
              flow =
                if passkey_realm == :app
                  start_sign_in_method!(locked_binding, ceremony, now, method: "passkey", phase: "passkey_assertion")
                end

              config = webauthn_config
              options = Webauthn::AssertionVerifier.options_for(config:, allow_ids: [], purpose: :direct_sign_in)
              challenge_id = Webauthn::ChallengeStore.new(session).issue!(
                challenge: options.challenge,
                purpose: :authentication,
                surface: passkey_realm,
                rp_id: config.rp_id,
                origin: config.origin,
                actor_global_key: "#{passkey_realm}:#{locked_binding.id}", durable: true, selected_identity_key:,
              )
              [challenge_id, Webauthn::OptionsSerializer.as_json(options), flow]
            end
          end

          def admitted_auth_session_cookie_matches_for_realm?(binding, raw_sid)
            model = auth_session_model
            ceremony = model.find_by(id: binding.admitted_auth_ceremony_session_id)
            return false unless ceremony&.admitted? && ceremony.admission_purpose == "authentication_handoff"

            actual_digest = model.digest_for(model.decode_sid(raw_sid))
            ActiveSupport::SecurityUtils.secure_compare(ceremony.sid_digest, actual_digest)
          end

          def webauthn_config
            Webauthn::RelyingPartyConfigResolver.resolve(Webauthn::Surface.for(passkey_realm))
          end

          def current_session_is_admitted_binding?(binding)
            raw_sid = read_auth_ceremony_sid_cookie
            return false if raw_sid.blank?

            auth_session = auth_session_model.find_active_by_raw_sid(raw_sid)
            auth_session&.id == binding.admitted_auth_ceremony_session_id && auth_session.admitted? &&
              auth_session.authorization_transaction_ref == binding.authorization_transaction.transaction_id
          end

          def current_auth_session!
            raw_sid = read_auth_ceremony_sid_cookie
            auth_session = auth_session_model.find_active_by_raw_sid(raw_sid)
            raise AuthCeremonySession::InvalidTransition unless auth_session&.admitted? &&
              auth_session.admission_purpose == "authentication_handoff"

            auth_session
          end

          def render_auth_backend_unavailable
            render plain: "認証サービスを利用できません。ログインを最初からやり直してください", status: :service_unavailable
          end

          def render_invalid
            render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
          end

          def render_passkey_refusal
            return if passkey_realm == :app && render_app_sign_in_expired_if_owned

            render_invalid
          end
        end
      end
    end
  end
end
