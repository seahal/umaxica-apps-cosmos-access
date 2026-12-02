# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      module BaseSignIn
        class ApplicationController < ActionController::API
          include ::DefaultNoStore
          include ::FqdnAvailabilityGate
          include ::BaseSignInRequests

          AUTHENTICATION_MODE = :open

          before_action :set_sign_in_request_binding!
          ensure_fqdn_gate_first!
          prepend_before_action :apply_default_no_store

          rescue_from ActionController::ParameterMissing, ActionController::BadRequest,
                      with: :render_base_sign_in_invalid_request
          rescue_from BaseSignInReservationWriter::Refused, with: :render_base_sign_in_refused
          rescue_from BaseSignInReservationWriter::DispositionNotDue,
                      OidcAuthorizationCodeRedemptionService::TokenIssuanceError,
                      ActiveRecord::ActiveRecordError, PG::Error, with: :render_base_sign_in_unavailable

          private

          def base_sign_in_client_id = "base-org-ww"

          def base_sign_in_realm = "org"

          def base_sign_in_resource_type = "operator"
        end
      end
    end
  end
end
