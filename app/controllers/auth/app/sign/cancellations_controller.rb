# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      class CancellationsController < In::PasskeysController
        AUTHENTICATION_MODE = :open

        public

        def create
          unless AppSignInPageBindingValue.matches?(session, params[:ceremony])
            return refuse_sign_entry_exit(:page_binding_mismatch, ended: true)
          end

          binding = sign_entry_exit_admission(enforce_curfew: false)
          return unless binding

          transaction = binding.authorization_transaction
          enforce_admission_curfew!(binding) unless transaction.canceled?
          ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
          reference, committed = commit_cancel!(transaction, binding, ceremony)
          if committed
            cancel_pending_telephone_registration(ceremony)
            delete_auth_ceremony_sid_cookie!
            reset_session
          else
            request.session_options[:skip] = true
          end

          uri = URI.join(OidcIssuer.for_resource_type("client"), visa_app_oidc_cancellation_path)
          uri.query = URI.encode_www_form(cancellation_ref: reference, transaction_ref: transaction.transaction_id)
          redirect_to(uri.to_s, status: :see_other, allow_other_host: true)
        rescue BaseAuthAdmissionCoordinator::Denied => e
          refuse_sign_entry_exit(e.code)
        rescue AuthCeremonySession::InvalidTransition
          refuse_sign_entry_exit(:ceremony_transition_refused)
        rescue ActiveRecord::RecordNotFound
          refuse_sign_entry_exit(:admission_record_missing)
        rescue ArgumentError
          refuse_sign_entry_exit(:invalid_cancel_request)
        rescue Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError, ActiveRecord::ConnectionNotEstablished
          render_auth_backend_unavailable
        end

        def destroy = create

        private

        def current_session_is_admitted_binding?(binding)
          return true if super

          raw_sid = read_auth_ceremony_sid_cookie
          return false if raw_sid.blank?

          ceremony = ClientAuthCeremonySession.find_cancelled_parent_cancel_replay_by_raw_sid(raw_sid)
          ceremony && ceremony.id == binding.admitted_auth_ceremony_session_id &&
            ceremony.authorization_transaction_ref == binding.authorization_transaction.transaction_id
        end

        def commit_cancel!(transaction, binding, ceremony)
          coordinator = BaseAuthAdmissionCoordinator
          preparation = coordinator.prepare_cancellation!(transaction:, ceremony_session_ref: ceremony.id.to_s)
          OpBaseAppRecord.connected_to(role: :writing) do
            transaction.with_lock do
              binding.lock!
              ceremony.lock!
              unless binding.redeemed? && binding.authorization_transaction_id == transaction.id &&
                  binding.admitted_auth_ceremony_session_id == ceremony.id
                raise BaseAuthAdmissionCoordinator::Denied.new("admission changed", code: "admission_inactive")
              end

              if transaction.canceled?
                next [cancel_replay_reference!(transaction, ceremony), false]
              end

              unless binding.curfew_at > binding.class.database_now
                raise BaseAuthAdmissionCoordinator::Denied.new(
                  "sign-in path curfew has passed", code: "expired_admission",
                )
              end

              issuance = coordinator.commit_cancellation!(transaction:, preparation:)
              ceremony.cancel!
              unless binding.curfew_at > binding.class.database_now
                raise BaseAuthAdmissionCoordinator::Denied.new(
                  "sign-in path curfew has passed", code: "expired_admission",
                )
              end
              [issuance.reference, true]
            end
          end
        end

        def cancel_replay_reference!(transaction, ceremony)
          now = transaction.class.database_now
          unless ceremony.cancelled? && transaction.canceled_at.present? &&
              now < transaction.canceled_at + BaseAuthAdmissionCoordinator::CONTINUATION_TTL
            raise BaseAuthAdmissionCoordinator::Denied.new("cancellation replay ended", code: "cancel_replay_ended")
          end

          BaseAuthAdmissionCoordinator.validate_authorization_cancellation_handoff!(
            handoff: transaction.cancellation_handoff_ciphertext,
            surface: "app", transaction_ref: transaction.transaction_id,
          )
          transaction.cancellation_handoff_ref
        end

        def cancel_pending_telephone_registration(ceremony)
          state = session[BaseAppEmailRegistrationSession::SESSION_KEY]
          return unless state.is_a?(Hash) && state["phase"] == "telephone_passkey" &&
            state["sid_digest"] == ceremony.sid_digest

          registration_id = state.fetch("registration_id")
          ClientAuthApiClient.new.call(
            operation: "registration_cancellation",
            attributes: {
              reg: registration_id,
              sub: registration_id,
              mth: "telephone",
              cer: state.fetch("ceremony"),
              browser_digest: ceremony.sid_digest,
            },
          )
        rescue JitSecurityJwtRegistry::ConfigurationError
          # Auth cancellation is already committed. Governance expires any unacknowledged claim.
          nil
        end
      end
    end
  end
end
