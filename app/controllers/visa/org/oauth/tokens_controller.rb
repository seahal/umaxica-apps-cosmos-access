# typed: false
# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      class TokensController < ActionController::API
        include ActionController::MimeResponds
        include ::RateLimit
        include ::FqdnAvailabilityGate
        include ::DefaultNoStore
        include OidcOpEndpoint
        include BaseOauthTokenEndpoint

        AUTHENTICATION_MODE = :open
        OIDC_RESOURCE_TYPE = "operator"

        rescue_from RateLimit::CounterUnavailable, with: :render_token_counter_unavailable

        prepend_before_action :enforce_fqdn_availability!
        prepend_before_action :apply_default_no_store
        before_action :skip_oauth_session!
        after_action :set_oauth_cache_headers
        rate_limit(
          to: 10,
          within: 1.minute,
          by: -> { request.remote_ip },
          scope: "visa_org_oauth_token",
          name: "token_exchange_ip",
          store: required_rate_limit_store,
          only: :create,
          with: -> {
            render_rate_limited(retry_after: 60)
          },
        )
      end
    end
  end
end
