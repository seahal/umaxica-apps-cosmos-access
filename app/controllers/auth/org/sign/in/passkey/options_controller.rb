# frozen_string_literal: true

module Auth
  module Org
    module Sign
      module In
        module Passkey
          class OptionsController < Auth::Org::Sign::In::PasskeysController
            include ::AuthPasskeyBrowserRequestSecurity

            AUTHENTICATION_MODE = :open

            rate_limit(
              to: 5,
              within: 1.minute,
              by: -> { passkey_rate_limit_key },
              scope: "auth_org_sign_in",
              name: "passkey_options_ip_burst",
              store: required_rate_limit_store,
              with: -> { render_rate_limited(retry_after: 60) },
            )
            rate_limit(
              to: 20,
              within: 15.minutes,
              by: -> { passkey_rate_limit_key },
              scope: "auth_org_sign_in",
              name: "passkey_options_ip_sustained",
              store: required_rate_limit_store,
              with: -> { render_rate_limited(retry_after: 900) },
            )

            before_action :require_auth_passkey_authenticity_token!, only: :create

            public

            def create
              return render_invalid unless current_passkey_page?

              admission = current_fapi_admission
              return render_invalid unless usable_passkey_admission?(admission)

              challenge_id, options = issue_challenge!(admission)
              render json: { challenge_id:, options: }
            rescue AuthCeremonySession::InvalidTransition, BaseAuthAdmissionCoordinator::Denied,
                   ActiveRecord::RecordNotFound, ArgumentError
              render_passkey_refusal
            end
          end
        end
      end
    end
  end
end
