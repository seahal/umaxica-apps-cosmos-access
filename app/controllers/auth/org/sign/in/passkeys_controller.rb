# frozen_string_literal: true

module Auth
  module Org
    module Sign
      module In
        class PasskeysController < Auth::App::Sign::In::PasskeysController
          include ::BrowserCeremonyHistoryCheck

          AUTHENTICATION_MODE = :open

          allow_browser versions: :modern, only: :show, if: -> { request.get? }

          public

          def show
            return verify_auth_ceremony_history(:org) if ceremony_history_check?

            return render_invalid unless passkey_navigation? && current_fapi_admission

            render "auth/org/sign/in/passkeys/show", layout: false, locals: { presenter: org_passkey_presenter }
          rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, ArgumentError
            render_invalid
          end

          private

          def org_passkey_presenter
            PasskeyPresenter.new(view_context:, ceremony: {})
          end

          def render_invalid
            render plain: t("sign.org.authentication.operation_unavailable"), status: :bad_request
          end
        end
      end
    end
  end
end
