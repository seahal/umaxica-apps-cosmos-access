# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      class InsController < In::PasskeysController
        include ::BrowserCeremonyHistoryCheck

        AUTHENTICATION_MODE = :open

        allow_browser versions: :modern, only: :show, if: -> { request.get? }

        public

        def show
          return verify_auth_ceremony_history(:app) if ceremony_history_check?

          return render_invalid unless passkey_navigation?

          binding = current_fapi_admission
          return render_app_sign_in_ended unless binding

          registration_entry = binding.registration_sign_in_entry?(session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY])
          return render_app_sign_in_ended if binding.sign_method_started? && !registration_entry

          return render_invalid unless admission_intent(binding) == "sign_in" ||
            session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY] == binding.entry_ref

          @show_toggle = admission_intent(binding) == "sign_in" &&
            %w(login create).exclude?(binding.authorization_transaction.oidc_prompt)
          response.headers["Referrer-Policy"] = "same-origin"
          render :show
        rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError
          render_app_sign_in_ended
        end

        private

        def render_invalid
          render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
        end

        def provider_form_origins
          %w(google apple).map { |provider| ExternalAuthentication::ProviderRegistry.fetch(provider).issuer }
        end
      end
    end
  end
end
