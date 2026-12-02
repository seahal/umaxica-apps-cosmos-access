# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      class CancellationsController < In::PasskeysController
        include ::AuthAppSignFlowBinding
        include ::CommonRedirect

        AUTHENTICATION_MODE = :open

        rate_limit(
          to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
          by: -> { request.remote_ip }, store: required_rate_limit_store,
          with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
          scope: "auth_app_sign_up_social", name: "ip_burst", only: :destroy,
          if: -> { %w(google apple).include?(request.path_parameters[:flow_method]) },
        )
        rescue_from RateLimit::CounterUnavailable, with: :render_auth_backend_unavailable

        public

        def create
          return cancel_passkey_step if request.query_parameters.key?("fb")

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

          redirect_to_app_oidc_cancellation(reference:, transaction_ref: transaction.transaction_id)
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

        def destroy
          phase = request.path_parameters[:flow_phase]
          return create unless phase

          cancel_registration_step(phase)
        rescue BaseAuthAdmissionCoordinator::Denied => e
          refuse_sign_entry_exit(e.code)
        rescue AuthCeremonySession::InvalidTransition, ActiveRecord::RecordNotFound, ArgumentError, KeyError,
               IdentitySocialCeremonyContract::Error
          refuse_sign_entry_exit(:invalid_cancel_request)
        rescue Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError, ActiveRecord::ConnectionNotEstablished
          render_auth_backend_unavailable
        end

        private

        def cancel_passkey_step
          binding = sign_entry_exit_admission
          return unless binding

          transaction = binding.authorization_transaction
          ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
          options = { method: "passkey", phase: "passkey_assertion" }
          unless sign_in_flow_gate(binding, ClientSignInFlow.database_now, **options, read_only: true)
            return with_live_authentication_admission!(binding) do |locked, _parent, _ceremony, now|
              sign_in_flow_gate(locked, now, **options)
              render_app_sign_in_ended
            end
          end

          reference, committed =
            commit_cancel!(transaction, binding, ceremony) do |locked|
            flow = sign_in_flow_gate(locked, ClientSignInFlow.database_now, **options)
            next false unless flow

            flow.cancel_sign_in!
            true
          end
          return render_app_sign_in_ended unless committed

          complete_method_cancellation(transaction, ceremony, reference)
        end

        def cancel_registration_step(phase)
          binding = current_fapi_admission
          return render_app_sign_in_ended unless binding

          method = request.path_parameters.fetch(:flow_method)
          transaction = binding.authorization_transaction
          ceremony = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
          options = { method:, phase: }
          unless sign_up_flow_gate(binding, ClientSignUpFlow.database_now, **options, read_only: true)
            return with_live_authentication_admission!(binding) do |locked, _parent, _ceremony, now|
              sign_up_flow_gate(locked, now, **options)
              render_app_sign_in_ended
            end
          end

          reference, committed =
            commit_cancel!(transaction, binding, ceremony) do |locked|
            flow = sign_up_flow_gate(locked, ClientSignUpFlow.database_now, **options)
            next false unless flow

            if (phase == "contact") && !registration_otp_current?(ceremony, method)
              next false
            end

            case method
            when "email", "telephone"
              cancel_registration_otp!(ceremony, method)
            when "google", "apple"
              next false unless consume_registration_candidate!(ceremony, method, phase)
            else
              raise ArgumentError, "unsupported registration method"
            end
            flow.cancel_sign_up!
            true
          end
          return render_app_sign_in_ended unless committed

          complete_method_cancellation(transaction, ceremony, reference)
        end

        def complete_method_cancellation(transaction, ceremony, reference)
          cancel_pending_telephone_registration(ceremony)
          delete_auth_ceremony_sid_cookie!
          reset_session
          redirect_to_app_oidc_cancellation(reference:, transaction_ref: transaction.transaction_id)
        end

        def consume_registration_candidate!(ceremony, method, phase)
          state = session[BaseAppEmailRegistrationSession::SESSION_KEY]
          stage = { "social_callback" => "confirmation", "contact_verified" => "birthdate" }.fetch(phase)
          return false unless state.is_a?(Hash) && state["method"] == method &&
            state["phase"] == "#{method}_#{stage}" &&
            state["sid_digest"] == ceremony.sid_digest

          candidate = IdentitySocialCeremonyCandidateStore.fetch!(state.fetch("candidate_ref"))
          return false unless candidate.surface == "app" && candidate.provider == method &&
            candidate.operation == "signup" && candidate.actor_ref == ceremony.sid_digest &&
            candidate.session_ref == ceremony.sid_digest &&
            candidate.transaction_id == ceremony.authorization_transaction_ref

          IdentitySocialCeremonyCandidateStore.consume!(candidate.ref)
          true
        end

        def cancel_registration_otp!(ceremony, method)
          scope = { operation: "sign_up",
                    surface: "app",
                    actor_ref: ceremony.authorization_transaction_ref,
                    session_ref: ceremony.sid_digest, }
          case method
          when "email"
            ClientEmailCeremonyTransaction.where(scope).order(id: :desc).first&.cancel_email_otp!
          when "telephone"
            ClientTelephoneCeremonyTransaction.where(scope).order(id: :desc).first&.cancel_telephone_otp!
          else
            raise ArgumentError, "unsupported registration method"
          end
        end

        def registration_otp_current?(ceremony, method)
          state = session[BaseAppEmailRegistrationSession::SESSION_KEY]
          return false unless state.is_a?(Hash) && state["sid_digest"] == ceremony.sid_digest &&
            state["phase"] == "#{method}_otp" && state["otp_ref"].is_a?(String)

          now = ClientSignUpFlow.database_now
          case method
          when "email"
            BaseAppEmailRegistrationOtpOperation.new(ceremony:).current?(transaction_ref: state.fetch("otp_ref"), now:)
          when "telephone"
            BaseAppTelephoneRegistrationOtpOperation.new(ceremony:).current?(
              transaction_ref: state.fetch("otp_ref"), now:,
            )
          else
            false
          end
        end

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

              if !block_given? && binding.sign_method_started?
                raise BaseAuthAdmissionCoordinator::Denied.new("authentication started", code: "method_started")
              end

              unless binding.curfew_at > binding.class.database_now
                raise BaseAuthAdmissionCoordinator::Denied.new(
                  "sign-in path curfew has passed", code: "expired_admission",
                )
              end

              next [nil, false] if block_given? && !yield(binding)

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
