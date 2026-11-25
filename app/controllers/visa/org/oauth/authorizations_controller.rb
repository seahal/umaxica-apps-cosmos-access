# typed: false
# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      class AuthorizationsController < ::Visa::Org::AuthorityController
        include ::OauthAuthorizeRateLimit
        include ::OauthAuthorizeRequestSizeLimit
        include ::OidcAuthorizationRequestErrors
        include ::OidcAuthorizationStart
        include ::BasePushedAuthorizationNavigation

        AUTHENTICATION_MODE = :open
        declare_authentication_mode! :open

        rescue_from GovernanceLookupUnavailableError, with: :render_sign_in_authority_unavailable!

        skip_before_action :normalize_visa_browser_region!, raise: false

        before_action :enforce_oauth_authorize_request_size!, only: %i(show create)
        before_action :enforce_oauth_authorize_rate_limits!, only: %i(show create)

        public

        def show
          return complete_pushed_authorization_bootstrap if params.key?(:ticket)
          return start_pushed_authorization if params.key?(:request_uri)

          refuse_direct_authorization!
        end

        def create
          refuse_direct_authorization!
        end

        private

        def authorization_bootstrap_path(ticket:)
          visa_org_oauth_authorization_path(ticket:)
        end

        def issue_fapi_auth_handoff(transaction, nonce)
          if transaction.oidc_prompt == "none"
            return ::BaseFapiSilentAuthorization.call!(transaction:, current_root: current_session)
          end

          issuance = BaseAuthAdmissionCoordinator.issue_handoff!(
            transaction:, base_browser_nonce: nonce, base_token: current_session,
          )
          URI::HTTPS.build(
            host: authorization_auth_host,
            path: "/ceremony_bindings",
            query: URI.encode_www_form(entry_ref: issuance.reference),
          ).to_s
        end

        def apply_default_no_store
          super
          response.headers["Referrer-Policy"] = "no-referrer"
        end

        def authorization_route_path = visa_org_oauth_authorization_path

        def authorization_surface = "org"

        def authorization_resource = current_session

        def authorization_resource_class = OperatorToken

        def authorization_resource_type = "operator"

        def authorization_auth_host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
      end
    end
  end
end
