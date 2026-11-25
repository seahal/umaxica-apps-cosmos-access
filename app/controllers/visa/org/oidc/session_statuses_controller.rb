# typed: false
# frozen_string_literal: true

module Visa
  module Org
    module Oidc
      class SessionStatusesController < ActionController::API
        include ::FqdnAvailabilityGate
        include ::DefaultNoStore
        include ::OidcOpEndpoint
        include ::VisaSessionStatusResponse

        AUTHENTICATION_MODE = :open
        VISA_REALM = "org"

        ensure_fqdn_gate_first!
        prepend_before_action :apply_default_no_store
        before_action :skip_oauth_session!
        after_action :set_oauth_cache_headers
      end
    end
  end
end
