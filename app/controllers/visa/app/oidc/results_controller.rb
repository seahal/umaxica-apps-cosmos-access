# typed: false
# frozen_string_literal: true

module Visa
  module App
    module Oidc
      class ResultsController < ::Visa::App::AuthorityController
        include ::BaseFapiAuthorizationResult

        AUTHENTICATION_MODE = :open
        declare_authentication_mode! :open

        skip_before_action :normalize_visa_browser_region!, raise: false
        before_action :apply_result_security_headers

        private

        def redirect_completed_base_authorization(transaction, finalized)
          if finalized.is_a?(Visa::App::OidcAuthorizationResultFinalizer::PendingResolution)
            return redirect_to(
              visa_app_sign_in_resolution_path(transaction_ref: transaction.transaction_id),
              status: :see_other,
            )
          end

          super
        end

        def result_surface = "app"

        def auth_host = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
      end
    end
  end
end
