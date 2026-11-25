# typed: false
# frozen_string_literal: true

module Visa
  module App
    module Oidc
      module Logouts
        class CompletionsController < ::Visa::App::AuthorityController
          include ::VisaAppOidcLogoutEndpoint

          AUTHENTICATION_MODE = :open

          declare_authentication_mode! :open

          public

          def show
            render_oidc_logout_completion
          end
        end
      end
    end
  end
end
