# frozen_string_literal: true

module Visa
  module App
    module Sign
      module In
        class ResolutionsController < ::Visa::App::AuthorityController
          include ::BaseFapiSessionResolution

          AUTHENTICATION_MODE = :open
          declare_authentication_mode! :open

          layout false

          skip_before_action :normalize_visa_browser_region!, raise: false
          before_action :apply_resolution_security_headers
          before_action :load_pending_authorization!, unless: :ceremony_history_check?

          rescue_from InvalidRequest,
                      BaseAuthAdmissionCoordinator::Denied,
                      VisaAppOidcAuthorizationResultFinalizer::Refused,
                      with: :render_invalid_resolution
          rescue_from Finalizer::Superseded, with: :render_superseded_resolution
          rescue_from ActiveRecord::ActiveRecordError, with: :render_resolution_unavailable

          private

          def result_surface = "app"

          def resolution_path = visa_app_sign_in_resolution_path

          def resolution_transaction_model = ClientOidcAuthorizationTransaction

          def maximum_resolution_sessions = ClientToken::MAX_TOTAL_SESSIONS_PER_USER

          def resolution_superseded?
            ClientOidcSessionResolution.superseded?(transaction: @resolution_transaction, binding: @resolution_binding)
          end
        end
      end
    end
  end
end
