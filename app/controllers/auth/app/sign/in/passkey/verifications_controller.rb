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
              return render_app_sign_in_ended unless current_passkey_page?

              admission = current_fapi_admission
              unless usable_passkey_admission?(admission)
                return (passkey_realm == :app) ? render_app_sign_in_ended : render_invalid
              end

              assertion_json = params.expect(:assertion_json)
              return render_invalid unless assertion_json.is_a?(String) &&
                assertion_json.bytesize.between?(1, MAX_ASSERTION_JSON_BYTES)

              assertion = JSON.parse(assertion_json)
              challenge = consume_authentication_challenge!(admission)
              result = verify_assertion(assertion, challenge)
              return render_invalid unless result
              return refuse_passkey_result(result) unless result.success?

              current_auth_session!
              if passkey_realm == :org
                with_live_authentication_admission!(admission) do |_locked_binding, _transaction, ceremony, _now|
                  ceremony.record_passkey_evidence!(
                    subject_ref: result.subject_ref, authentication_epoch: result.authentication_epoch,
                  )
                end
                redirect_to(auth_org_sign_oidc_handoff_path, status: :see_other)
              else
                with_live_authentication_admission!(admission) do |_locked_binding, _transaction, ceremony, _now|
                  ceremony.record_authentication_evidence!(
                    method: "passkey", subject_ref: result.subject_ref,
                    authentication_epoch: result.authentication_epoch,
                  )
                end
                redirect_to(auth_app_sign_oidc_handoff_path, status: :see_other)
              end
            rescue JSON::ParserError, KeyError, ArgumentError, ActionController::ParameterMissing,
                   Webauthn::ChallengeStore::ChallengeError,
                   AuthCeremonySession::InvalidTransition, BaseAuthAdmissionCoordinator::Denied
              render_passkey_refusal
            rescue ActiveRecord::ActiveRecordError
              render_auth_backend_unavailable
            end

            private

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
                Webauthn::ChallengeStore.new(session).consume_fapi!(
                  params.expect(:challenge_id),
                  purpose: :authentication,
                  surface: passkey_realm,
                  rp_id: webauthn_config.rp_id,
                  origin: webauthn_config.origin,
                  actor_global_key: "#{passkey_realm}:#{locked_binding.id}",
                  require_selected_identity: passkey_realm == :app,
                )
              end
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
