# frozen_string_literal: true

module Visa
  module App
    module Oidc
      class TogglesController < ResultsController
        AUTHENTICATION_MODE = :open
        CLIENT_ID = "base-app-ww"

        public

        def show
          return render_invalid unless document_navigation_request? && !speculative_navigation_request?

          query = request.query_string
          return render_invalid if query.bytesize > 4096

          parameters = URI.decode_www_form(query)
          return render_invalid unless parameters.one? && parameters.first.first == "toggle_handoff"

          handoff = parameters.first.last

          transaction, target, ceremony, entry_ref, expires_at =
            BaseAuthAdmissionCoordinator.read_switch_handoff!(handoff:, surface: "app")
          transaction = ClientOidcAuthorizationTransaction.includes(:par_context).find(transaction.id)
          return render_invalid unless transaction.client_id == CLIENT_ID &&
            trusted_callback_destination?(transaction)

          complete_switch!(transaction, ceremony, target, entry_ref, expires_at)
          redirect_to(
            auth_app_ceremony_bindings_url(entry_ref:, host: auth_host, protocol: "https"),
            status: :see_other, allow_other_host: true,
          )
        rescue BaseAuthAdmissionCoordinator::Denied, AuthAdmissionBinding::InvalidTransition,
               AuthCeremonySession::InvalidTransition, ActiveRecord::RecordNotFound, ArgumentError, KeyError,
               Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError
          render_invalid
        end

        private

        def complete_switch!(transaction, ceremony, target, entry_ref, expires_at)
          OpBaseAppRecord.connected_to(role: :writing) do
            transaction.with_lock do
              BaseAuthAdmissionCoordinator.validate_switch_request!(transaction:, target:)
              now = transaction.class.database_now
              raise ActiveRecord::RecordNotFound unless expires_at > now

              source = validate_base_result_browser_binding!(
                transaction, source_auth_session_id: ceremony.id, allow_switched: true,
              )
              if source.switched?
                verify_successor!(transaction, entry_ref, now)
              else
                ceremony.lock!
                unless ceremony.admitted? && !BaseAuthAdmissionCoordinator.switch_ceremony_progressed?(source, ceremony)
                  raise AuthCeremonySession::InvalidTransition
                end

                ceremony.cancel!
                BaseAuthAdmissionCoordinator.issue_switch_admission!(
                  transaction:, source_auth_session: ceremony, target:, entry_ref:,
                  base_browser_nonce: base_admission_browser_nonce, base_token: current_session,
                )
              end
            end
          end
        end

        def verify_successor!(transaction, entry_ref, now)
          successor = ClientAuthAdmissionBinding.lock.find_by!(
            authorization_transaction_id: transaction.id, entry_ref:,
          )
          raise ActiveRecord::RecordNotFound unless successor.live?(now:)
          return if BaseAuthAdmissionCoordinator.switch_successor_transport_available?(entry_ref)

          raise ActiveRecord::RecordNotFound
        end
      end
    end
  end
end
