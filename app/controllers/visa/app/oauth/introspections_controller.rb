# frozen_string_literal: true

module Visa
  module App
    module Oauth
      class IntrospectionsController < ::Visa::IntrospectionsController
        AUTHENTICATION_MODE = :open

        private

        def resource_type = "client"
      end
    end
  end
end
