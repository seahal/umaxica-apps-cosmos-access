# frozen_string_literal: true

module Visa
  module App
    module Sign
      module In
        class SessionDeliveriesController < ::Visa::App::AuthorityController
          include ::BaseSignInBrowserDelivery

          AUTHENTICATION_MODE = :open
          declare_authentication_mode! :open

          skip_before_action :normalize_visa_browser_region!
          before_action :set_browser_delivery_headers
        end
      end
    end
  end
end
