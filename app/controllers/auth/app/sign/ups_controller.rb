# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      class UpsController < In::PasskeysController
        include ::BrowserCeremonyHistoryCheck

        AUTHENTICATION_MODE = :open

        public

        def show
          return verify_auth_ceremony_history(:app) if ceremony_history_check?

          render_sign_up_page(:show)
        end

        private

        def passkey_script? = false

        def provider_form_origins
          %w(google apple).map { |provider| ExternalAuthentication::ProviderRegistry.fetch(provider).issuer }
        end

        def render_sign_up_page(template, **locals)
          return render_invalid unless passkey_navigation?

          binding = current_fapi_admission
          return render_app_sign_in_ended unless binding
          return render_app_sign_in_ended if binding.sign_method_started?

          return render_invalid unless admission_intent(binding) == "sign_up"

          @show_toggle = binding.authorization_transaction.oidc_prompt != "create"
          response.headers["Referrer-Policy"] = "same-origin"
          render template, locals:
        rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError
          render_app_sign_in_ended
        end
      end
    end
  end
end
