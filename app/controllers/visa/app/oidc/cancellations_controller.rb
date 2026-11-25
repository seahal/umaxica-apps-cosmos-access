# typed: false
# frozen_string_literal: true

module Visa
  module App
    module Oidc
      class CancellationsController < ResultsController
        AUTHENTICATION_MODE = :open

        public

        def show
          return render_invalid unless document_navigation_request?
          return render_invalid if speculative_navigation_request?

          parsed = parsed_result_query(reference_key: "cancellation_ref")
          return render_invalid unless parsed

          transaction = ClientOidcAuthorizationTransaction.includes(:par_context).find_by(
            transaction_id: parsed.fetch("transaction_ref"), surface: "app",
          )
          return render_invalid unless transaction&.canceled? && trusted_callback_destination?(transaction)
          return render_invalid unless parsed.fetch("cancellation_ref") == transaction.cancellation_handoff_ref

          validate_base_result_browser_binding!(transaction, cancellation: true)
          BaseAuthAdmissionCoordinator.read_authorization_cancellation_handoff!(
            handoff: transaction.cancellation_handoff_ciphertext, surface: "app",
            transaction_ref: transaction.transaction_id,
          )

          redirect_to(
            authorization_callback_location(transaction, error: "access_denied"),
            status: :see_other, allow_other_host: true,
          )
        rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, KeyError, ArgumentError
          render_invalid
        end
      end
    end
  end
end
