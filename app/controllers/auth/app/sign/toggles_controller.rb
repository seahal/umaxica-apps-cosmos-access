# frozen_string_literal: true

module Auth
  module App
    module Sign
      class TogglesController < In::PasskeysController
        AUTHENTICATION_MODE = :open
        TARGETS = { "sign_in" => "sign_up", "sign_up" => "sign_in" }.freeze

        public

        def create
          response.set_header("Referrer-Policy", "no-referrer")
          unless request.origin == request.base_url
            return refuse_sign_entry_exit(request.origin.blank? ? :origin_missing : :origin_mismatch)
          end
          unless request.headers["Sec-Fetch-Site"] == "same-origin"
            return refuse_sign_entry_exit(:fetch_site_not_same_origin)
          end
          unless AppSignInPageBindingValue.matches?(session, params[:ceremony])
            return refuse_sign_entry_exit(:page_binding_mismatch, ended: true)
          end

          binding = sign_entry_exit_admission
          return unless binding

          transaction = binding.authorization_transaction
          target = params[:to]
          handoff = issue_handoff!(transaction, binding, target)
          uri = URI.join(OidcIssuer.for_resource_type("client"), visa_app_oidc_toggle_path)
          uri.query = URI.encode_www_form(toggle_handoff: handoff)
          redirect_to(uri.to_s, status: :see_other, allow_other_host: true)
        rescue BaseAuthAdmissionCoordinator::Denied => e
          refuse_sign_entry_exit(e.code)
        rescue AuthCeremonySession::InvalidTransition
          refuse_sign_entry_exit(:ceremony_transition_refused)
        rescue ActiveRecord::RecordNotFound
          refuse_sign_entry_exit(:admission_record_missing)
        rescue ArgumentError
          refuse_sign_entry_exit(:invalid_switch_request)
        end

        private

        def issue_handoff!(transaction, binding, target)
          OpBaseAppRecord.connected_to(role: :writing) do
            ClientAuthCeremonySession.transaction do
              parent = ClientOidcAuthorizationTransaction.lock.find(transaction.id)
              current_binding = ClientAuthAdmissionBinding.lock.find(binding.id)
              unless current_binding.redeemed?
                raise BaseAuthAdmissionCoordinator::Denied.new("admission changed", code: "admission_inactive")
              end

              intent = AuthEntryIntentResolver.call(
                prompt: parent.oidc_prompt,
                entry_intent: current_binding.entry_intent,
              )
              unless target.is_a?(String) && TARGETS[intent.to_s] == target && parent.oidc_prompt != "create"
                raise BaseAuthAdmissionCoordinator::Denied.new("invalid toggle target", code: "invalid_switch_target")
              end

              ceremony = ClientAuthCeremonySession.lock.find(current_binding.admitted_auth_ceremony_session_id)
              if current_binding.sign_method_started?
                raise BaseAuthAdmissionCoordinator::Denied.new("authentication started", code: "method_started")
              end

              if current_contact_flow?(ceremony)
                raise BaseAuthAdmissionCoordinator::Denied.new(
                  "authentication started",
                  code: "method_in_progress_in_session",
                )
              end
              if BaseAuthAdmissionCoordinator.switch_ceremony_progressed?(current_binding, ceremony)
                raise BaseAuthAdmissionCoordinator::Denied.new("authentication started", code: "method_started")
              end

              BaseAuthAdmissionCoordinator.issue_switch_handoff!(
                transaction: parent, ceremony_session: ceremony,
                target:,
              )
            end
          end
        end

        def current_contact_flow?(ceremony)
          [BaseAppEmailSignInsController::SIGN_IN_KEY, BaseAppEmailRegistrationSession::SESSION_KEY].any? do |key|
            context = session[key]
            context.is_a?(Hash) && context["sid_digest"] == ceremony.sid_digest
          end
        end
      end
    end
  end
end
