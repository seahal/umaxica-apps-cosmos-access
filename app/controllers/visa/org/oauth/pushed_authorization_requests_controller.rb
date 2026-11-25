# typed: false
# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      class PushedAuthorizationRequestsController < ActionController::API
        include ActionController::MimeResponds
        include ::RateLimit
        include ::FqdnAvailabilityGate
        include ::DefaultNoStore
        include ::OidcOpEndpoint
        include ::BaseOauthPushedAuthorizationRequestEndpoint

        AUTHENTICATION_MODE = :open
        OIDC_RESOURCE_TYPE = "operator"
        AUTHORIZE_PROFILE = RateLimitProfiles.oauth_authorize

        ensure_fqdn_gate_first!
        prepend_before_action :apply_default_no_store
        before_action :skip_oauth_session!
        before_action :enforce_pushed_authorization_request_body_size!, only: :create
        rate_limit(
          to: AUTHORIZE_PROFILE.ip_surface.to,
          within: AUTHORIZE_PROFILE.ip_surface.within,
          by: -> { request.remote_ip },
          scope: "visa_org_oauth_par",
          name: "par_ip",
          store: rate_limit_store,
          only: :create,
          with: -> { render_rate_limited(retry_after: AUTHORIZE_PROFILE.ip_surface.retry_after) },
        )
        rate_limit(
          to: AUTHORIZE_PROFILE.browser_client.to,
          within: AUTHORIZE_PROFILE.browser_client.within,
          by: -> { "#{request.remote_ip}:#{params[:client_id]}" },
          scope: "visa_org_oauth_par",
          name: "par_client",
          store: rate_limit_store,
          only: :create,
          with: -> { render_rate_limited(retry_after: AUTHORIZE_PROFILE.browser_client.retry_after) },
        )
        before_action :parse_pushed_authorization_request_form!, only: :create
        after_action :set_oauth_cache_headers

        public

        def create
          super
        end

        private

        def pushed_authorization_request_surface = "org"

        def pushed_authorization_request_resource_type = OIDC_RESOURCE_TYPE
      end
    end
  end
end
