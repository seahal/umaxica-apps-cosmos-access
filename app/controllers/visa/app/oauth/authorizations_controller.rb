# typed: false
# frozen_string_literal: true

module Visa
  module App
    module Oauth
      class AuthorizationsController < ::Visa::App::AuthorityController
        include ::OauthAuthorizeRateLimit
        include ::OauthAuthorizeRequestSizeLimit
        include ::OidcAuthorizationRequestErrors
        include ::OidcAuthorizationStart
        include ::BasePushedAuthorizationNavigation

        AUTHENTICATION_MODE = :open
        declare_authentication_mode! :open

        rescue_from GovernanceLookupUnavailableError, with: :render_sign_in_authority_unavailable!

        skip_before_action :normalize_visa_browser_region!, raise: false

        before_action :enforce_oauth_authorize_request_size!, only: %i(show create bootstrap)
        before_action :enforce_oauth_authorize_rate_limits!, only: %i(show create bootstrap)

        public

        def show
          return start_pushed_authorization if params.key?(:request_uri)

          refuse_direct_authorization!
        end

        def bootstrap = complete_pushed_authorization_bootstrap

        def create
          refuse_direct_authorization!
        end

        private

        def authorization_bootstrap_path(ticket:)
          visa_app_oauth_authorization_bootstrap_path(ticket:)
        end

        def issue_fapi_auth_handoff(transaction, nonce, entry_intent: nil)
          if transaction.oidc_prompt == "none"
            return ::BaseFapiSilentAuthorization.call!(transaction:, current_root: current_session)
          end

          if transaction.oidc_prompt.nil?
            reused = ::BaseFapiSilentAuthorization.reuse_interactive_if_eligible!(
              transaction:, current_root: current_session,
            )
            return reused if reused
          end

          issuance = BaseAuthAdmissionCoordinator.issue_handoff!(
            transaction:, base_browser_nonce: nonce, base_token: current_session, entry_intent:,
          )
          auth_host = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
          URI::HTTPS.build(
            host: auth_host,
            path: "/ceremony",
            query: URI.encode_www_form(entry_ref: issuance.reference),
          ).to_s
        end

        def apply_default_no_store
          super
          response.headers["Referrer-Policy"] = "no-referrer"
        end

        def authorization_route_path = visa_app_oauth_authorization_path

        def authorization_surface = "app"

        def authorization_resource = current_session

        def authorization_resource_class = ClientToken

        def authorization_resource_type = "client"
      end
    end
  end
end
