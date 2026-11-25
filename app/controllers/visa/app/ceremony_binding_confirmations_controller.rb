# typed: false
# frozen_string_literal: true

module Visa
  module App
    class CeremonyBindingConfirmationsController < AuthorityController
      include ::BaseFapiVisaConfirmation

      AUTHENTICATION_MODE = :open

      private

      def auth_ceremony_binding_url(entry_ref)
        host = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
        auth_app_ceremony_bindings_url(entry_ref:, host:, protocol: "https")
      end
    end
  end
end
