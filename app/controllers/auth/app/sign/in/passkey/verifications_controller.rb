# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      module In
        module Passkey
          class VerificationsController < ::Auth::App::Sign::In::PasskeysController
            include ::AuthPasskeyBrowserRequestSecurity

            AUTHENTICATION_MODE = :open
            rate_limit(
              to: 5, within: 1.minute, by: -> { passkey_rate_limit_key },
              scope: "auth_app_sign_in", name: "passkey_verification_ip_burst", store: required_rate_limit_store,
              with: -> { render_rate_limited(retry_after: 60) },
            )
            rate_limit(
              to: 20, within: 15.minutes, by: -> { passkey_rate_limit_key },
              scope: "auth_app_sign_in", name: "passkey_verification_ip_sustained", store: required_rate_limit_store,
              with: -> { render_rate_limited(retry_after: 900) },
            )

            before_action :require_auth_passkey_authenticity_token!, only: :create

            public

            def create
              return render_app_sign_in_ended unless passkey_realm == :org || sign_flow_binding

              admission = current_fapi_admission
              unless admission && (passkey_realm == :app || usable_passkey_admission?(admission))
                return (passkey_realm == :app) ? render_app_sign_in_ended : render_invalid
              end
              return verify_app_flow(admission) if passkey_realm == :app

              assertion = parsed_assertion
              return render_invalid unless assertion

              challenge = consume_authentication_challenge!(admission)
              result = verify_assertion(assertion, challenge)
              return render_invalid unless result
              return refuse_passkey_result(result) unless result.success?

              current_auth_session!
              with_live_authentication_admission!(admission) do |_binding, _transaction, ceremony, _now|
                ceremony.record_passkey_evidence!(
                  subject_ref: result.subject_ref, authentication_epoch: result.authentication_epoch,
                )
              end
              redirect_to(auth_org_sign_oidc_handoff_path, status: :see_other)
            rescue JSON::ParserError, KeyError, ArgumentError, ActionController::ParameterMissing,
                   Webauthn::ChallengeStore::ChallengeError,
                   AuthCeremonySession::InvalidTransition, BaseAuthAdmissionCoordinator::Denied
              render_passkey_refusal
            rescue ActiveRecord::ActiveRecordError
              render_auth_backend_unavailable
            end

            private

            def parsed_assertion
              json = params.expect(:assertion_json)
              JSON.parse(json) if json.is_a?(String) && json.bytesize.between?(1, MAX_ASSERTION_JSON_BYTES)
            end

            def verify_app_flow(admission)
              assertion, challenge = prepare_app_verification(admission)
              return if performed?

              result = verify_assertion(assertion, challenge)
              with_live_authentication_admission!(admission) do |binding, _transaction, ceremony, now|
                flow = sign_in_flow_gate(
                  binding, now, method: "passkey", phase: "passkey_assertion", halt_on_mismatch: false,
                )
                next render_app_sign_in_ended unless flow

                if result&.success?
                  flow.complete_sign_in!
                  path = authentication_completion_path(
                    ceremony, method: "passkey", subject_ref: result.subject_ref,
                              authentication_epoch: result.authentication_epoch,
                  )
                  redirect_to(path, status: :see_other)
                else
                  flow.halt_sign_in!
                  session.delete(LOCATOR_KEY)
                  result ? refuse_passkey_result(result) : render_invalid
                end
              end
            end

            def prepare_app_verification(admission)
              with_live_authentication_admission!(admission) do |binding, _transaction, _ceremony, now|
                flow = sign_in_flow_gate(binding, now, method: "passkey", phase: "passkey_assertion")
                next render_app_sign_in_ended unless flow

                assertion = parsed_assertion
                next render_invalid unless assertion

                [assertion, consume_locked_challenge!(binding)]
              end
            end

            def verify_assertion(assertion, challenge)
              if passkey_realm == :org
                return ClientAuthPasskeyAuthenticator.new(realm: :org).call(credential_params: assertion, challenge:)
              end

              key = challenge.selected_identity_key
              subject = key.delete_prefix("app:") if key.start_with?("app:")
              return if subject.blank? || subject == "0"

              result = ClientAuthPasskeyAuthenticator.new(realm: :app).call(
                credential_params: assertion, challenge: challenge.challenge, expected_subject: subject,
              )
              return if result.success? && result.subject_ref != subject

              result
            end

            def consume_authentication_challenge!(admission)
              with_live_authentication_admission!(admission) do |locked_binding, _transaction, _ceremony, _now|
                consume_locked_challenge!(locked_binding)
              end
            end

            def consume_locked_challenge!(binding)
              config = webauthn_config
              Webauthn::ChallengeStore.new(session).consume_fapi!(
                params.expect(:challenge_id),
                purpose: :authentication,
                surface: passkey_realm,
                rp_id: config.rp_id,
                origin: config.origin,
                actor_global_key: "#{passkey_realm}:#{binding.id}",
                require_selected_identity: passkey_realm == :app,
              )
            end

            def refuse_passkey_result(result)
              reason = result.unavailable? ? "backend_unavailable" : "credential_refused"
              Rails.logger.info(JitLogEvent.format("auth.passkey.refused", reason:))
              result.unavailable? ? render_auth_backend_unavailable : render_invalid
            end
          end
        end
      end
    end
  end
end
