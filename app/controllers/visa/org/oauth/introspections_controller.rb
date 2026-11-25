# frozen_string_literal: true

module Visa
  module Org
    module Oauth
      class IntrospectionsController < ::Visa::IntrospectionsController
        AUTHENTICATION_MODE = :open

        private

        def resource_type = "operator"
      end
    end
  end
end
