# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      module In
        class PasskeyPresenter
          def initialize(
            view_context:, ceremony:, identifier:, identifier_error:, turnstile_site_key:, turnstile_action:,
            turnstile_cdata:, identifier_type: "email"
          )
            @view_context = view_context
            @turnstile_site_key = turnstile_site_key
            @turnstile_action = turnstile_action
            @turnstile_cdata = turnstile_cdata
            @ceremony = ceremony
            @identifier = identifier
            @selected_identifier_type = (identifier_type == "telephone") ? "telephone" : "email"
            @identifier_error = identifier_error == true
          end

          public

          attr_reader :identifier, :ceremony, :selected_identifier_type, :turnstile_site_key, :turnstile_action,
                      :turnstile_cdata

          def turnstile_script_origin = Auth::App::Sign::In::PasskeysController::TURNSTILE_SCRIPT_ORIGIN

          def turnstile_failed_message = I18n.t("sign.app.authentication.passkey.new.turnstile_failed")

          def language = I18n.locale.to_s

          def page_title = I18n.t("sign.app.authentication.passkey.new.page_title")

          def description = I18n.t("sign.app.authentication.passkey.new.description")

          def checking_message = I18n.t("sign.app.authentication.passkey.new.checking")

          def failed_message = I18n.t("sign.app.authentication.passkey.new.failed")

          def verified_message = I18n.t("sign.app.authentication.passkey.new.verified")

          def submit_label = I18n.t("sign.app.authentication.passkey.new.submit")

          def submit_assertion_label = I18n.t("sign.app.authentication.passkey.new.submit_assertion")

          def operation_unavailable_message = I18n.t("sign.app.authentication.operation_unavailable")

          def email_label = I18n.t("sign.app.authentication.identifier_fields.email")

          def telephone_label = I18n.t("sign.app.authentication.identifier_fields.telephone")

          def email_placeholder = "user@example.com"

          def telephone_placeholder = "+81 90 1234 5678"

          def email_maxlength = 320

          def telephone_maxlength = 320

          def email_value = (@identifier if selected_identifier_type == "email")

          def telephone_value = (@identifier if selected_identifier_type == "telephone")

          def identifier_label = I18n.t("sign.app.authentication.passkey.new.pii_label")

          def identifier_placeholder = I18n.t("sign.app.authentication.passkey.new.pii_placeholder")

          def identifier_error? = @identifier_error

          def identifier_error_message = I18n.t("sign.app.authentication.passkey.new.identifier_required")

          def back_url = view_context.auth_app_sign_in_path

          def options_url = view_context.auth_app_sign_in_passkey_options_path(ceremony)

          def verification_url = view_context.auth_app_sign_in_passkey_verification_path(ceremony)

          def cancellation_url = view_context.auth_app_sign_cancellation_path

          def cancellation_params = ceremony

          private

          attr_reader :view_context
        end
      end
    end
  end
end
