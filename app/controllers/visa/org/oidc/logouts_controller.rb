# typed: false
# frozen_string_literal: true

module Visa
  module Org
    module Oidc
      class LogoutsController < Visa::Org::AuthorityController
        include ::VisaOrgOidcLogoutEndpoint

        AUTHENTICATION_MODE = :open

        declare_authentication_mode! :open
        after_action :sign_out_notice_cache_headers!, only: %i(show create)

        public

        def show
          handle_oidc_end_session_request
        end

        def create
          handle_oidc_end_session_request
        end

        private

        def allow_expired_session_access? = true
      end
    end
  end
end
