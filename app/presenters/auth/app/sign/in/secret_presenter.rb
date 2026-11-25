# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      module In
        class SecretPresenter
          IDENTIFIER_MAXLENGTH = 320
          SECRET_MAXLENGTH = 32

          def initialize(view_context:, ceremony:, error:, turnstile_action:, turnstile_site_key:, turnstile_cdata:,
                         identifier_type: nil, identifier: nil)
            @view_context = view_context
            @ceremony = ceremony
            @error = error
            @selected_identifier_type = (identifier_type == "telephone") ? "telephone" : "email"
            @identifier = identifier if %w(email telephone).include?(identifier_type) && identifier.is_a?(String)
            @turnstile_action = turnstile_action
            @turnstile_site_key = turnstile_site_key
            @turnstile_cdata = turnstile_cdata
          end

          public

          attr_reader :selected_identifier_type, :ceremony, :turnstile_action, :turnstile_site_key, :turnstile_cdata

          def language = I18n.locale.to_s

          def page_title = I18n.t("sign.app.authentication.secret.new.page_title")

          def email_label = I18n.t("sign.app.authentication.identifier_fields.email")

          def telephone_label = I18n.t("sign.app.authentication.identifier_fields.telephone")

          def email_placeholder = "user@example.com"

          def telephone_placeholder = "+81 90 1234 5678"

          def email_maxlength = IDENTIFIER_MAXLENGTH

          def telephone_maxlength = IDENTIFIER_MAXLENGTH

          def email_value = (@identifier if selected_identifier_type == "email")

          def telephone_value = (@identifier if selected_identifier_type == "telephone")

          def identifier_label = I18n.t("sign.app.authentication.secret.identifier_label")

          def secret_label = I18n.t("sign.app.authentication.secret.label")

          def submit_label = I18n.t("sign.app.authentication.secret.submit")

          def identifier_maxlength = IDENTIFIER_MAXLENGTH

          def secret_maxlength = SECRET_MAXLENGTH

          def identifier_autocomplete = "username"

          def secret_autocomplete = "one-time-code"

          def error? = error == true

          def error_message = I18n.t("sign.app.authentication.secret.create.invalid")

          def turnstile_validation_failed_message
            I18n.t("sign.app.registration.email.create.turnstile_validation_failed")
          end

          def back_path = view_context.auth_app_sign_in_path

          def form_path = view_context.auth_app_sign_in_secret_path(ceremony)

          def cancel_path = view_context.auth_app_sign_cancellation_path

          def cancel_params = ceremony

          private

          attr_reader :view_context, :error
        end
      end
    end
  end
end
