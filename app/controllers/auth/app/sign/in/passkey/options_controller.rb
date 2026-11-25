# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      module In
        module Passkey
          class OptionsController < ::Auth::App::Sign::In::PasskeysController
            include ::AuthPasskeyBrowserRequestSecurity
            include ::MinimumResponseBudget

            AUTHENTICATION_MODE = :open

            before_action :start_minimum_response_budget
            after_action :enforce_minimum_response_budget

            rate_limit(
              to: 5, within: 1.minute, by: -> { passkey_rate_limit_key },
              scope: "auth_app_sign_in", name: "passkey_options_ip_burst", store: required_rate_limit_store,
              with: -> { render_rate_limited(retry_after: 60) },
            )
            rate_limit(
              to: 20, within: 15.minutes, by: -> { passkey_rate_limit_key },
              scope: "auth_app_sign_in", name: "passkey_options_ip_sustained", store: required_rate_limit_store,
              with: -> { render_rate_limited(retry_after: 900) },
            )

            before_action :require_auth_passkey_authenticity_token!, only: :create

            public

            def create
              return render_app_sign_in_ended unless current_passkey_page?

              admission = current_fapi_admission
              unless usable_passkey_admission?(admission)
                return (passkey_realm == :app) ? render_app_sign_in_ended : render_invalid
              end

              if passkey_realm == :app && !SignEntryAvailabilityResolver.call(
                surface: "app",
                flow: "sign_in",
              ).available?
                return render_auth_backend_unavailable
              end

              selected_identity_key = nil
              if passkey_realm == :app
                identifier_type = params[:identifier_type]
                identifier =
                  case identifier_type
                  when "email" then params[:email]
                  when "telephone" then params[:telephone]
                  end
                unless identifier.is_a?(String) && identifier.present?
                  return render plain: t("sign.app.authentication.passkey.new.identifier_required"),
                                status: :unprocessable_content
                end

                identity = PasskeySignInIdentityResolverQuery.new.call(
                  identifier:,
                  identifier_type: identifier_type.to_sym,
                )
                selected_identity_key = "app:#{identity&.subject_ref || 0}"
              end

              challenge_id, options = issue_challenge!(admission, selected_identity_key:)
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
