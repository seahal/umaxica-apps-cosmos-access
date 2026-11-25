# typed: false
# frozen_string_literal: true

module Auth
  module Org
    module Sign
      module In
        class PasskeyPresenter
          def initialize(view_context:, ceremony:)
            @view_context = view_context
            @ceremony = ceremony
          end

          public

          attr_reader :ceremony

          def language = I18n.locale.to_s

          def page_title = I18n.t("sign.org.authentication.passkey.new.page_title")

          def description = I18n.t("sign.org.authentication.passkey.new.description")

          def checking_message = I18n.t("sign.org.authentication.passkey.new.checking")

          def failed_message = I18n.t("sign.org.authentication.passkey.new.failed")

          def verified_message = I18n.t("sign.org.authentication.passkey.new.verified")

          def submit_label = I18n.t("sign.org.authentication.passkey.new.submit")

          def submit_assertion_label = I18n.t("sign.org.authentication.passkey.new.submit_assertion")

          def operation_unavailable_message = I18n.t("sign.org.authentication.operation_unavailable")

          def back_url = view_context.auth_org_sign_in_path

          def new_url = view_context.new_auth_org_sign_in_passkey_path

          def options_url = view_context.auth_org_sign_in_passkey_options_path(ceremony)

          def verification_url = view_context.auth_org_sign_in_passkey_verification_path(ceremony)

          def cancellation_url = view_context.auth_org_sign_cancellation_path

          def cancellation_params = ceremony

          private

          attr_reader :view_context
        end
      end
    end
  end
end
