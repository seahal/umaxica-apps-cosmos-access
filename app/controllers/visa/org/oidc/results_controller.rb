# typed: false
# frozen_string_literal: true

module Visa
  module Org
    module Oidc
      class ResultsController < ::Visa::Org::AuthorityController
        include ::BaseFapiAuthorizationResult

        AUTHENTICATION_MODE = :open
        declare_authentication_mode! :open

        skip_before_action :normalize_visa_browser_region!, raise: false
        before_action :apply_result_security_headers

        private

        def result_surface = "org"

        def auth_host = Rails.configuration.x.boot_config.fetch(:hosts).auth_staff.host
      end
    end
  end
end
