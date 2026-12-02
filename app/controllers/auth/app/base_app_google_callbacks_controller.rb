# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppGoogleCallbacksController < ::ApplicationController
      include ::AppSignInEndedResponse
      include ::AuthCeremonySidCookie
      include ::BrowserNavigationRequest
      include ::AuthAppSignFlowBinding

      AUTHENTICATION_MODE = :open

      before_action :set_google_callback_headers

      public

      def show
        return refuse unless document_navigation_request? && !speculative_navigation_request?

        provider = request.path_parameters.fetch(:provider)
        context_key = "base_app_#{provider}_registration_oauth"
        context = session[context_key]
        return render_app_sign_in_ended unless context.is_a?(Hash) && request.env["omniauth.auth"].present?

        intent = context["intent"]
        return refuse unless %w(login signup).include?(intent)

        admitted = BaseAppGoogleRegistrationAdmission.resolve!(
          entry_ref: session[BaseFapiAuthAdmission::SESSION_KEY], raw_sid: read_auth_ceremony_sid_cookie, intent:,
          registration_sign_in_ref: session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY],
        )
        return refuse unless context == BaseAppGoogleRegistrationAdmission.context_for(admitted, intent:)

        callback = verify_provider_callback(provider)
        return refuse unless callback&.verified?

        destination =
          if intent == "login"
            complete_sign_in(admitted, callback.principal)
          else
            accept_registration(admitted, callback, provider)
          end
        return if performed?

        session.delete(context_key)
        redirect_to(destination, status: :see_other)
      rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound, AuthCeremonySession::InvalidTransition
        render_app_sign_in_ended
      rescue IdentitySocialCeremonyContract::Error, ArgumentError, KeyError
        refuse
      rescue ActiveRecord::ConnectionNotEstablished
        unavailable
      end

      private

      def accept_registration(admitted, callback, provider)
        accept_callback!(admitted, "signup") do |ceremony, binding, now|
          if binding.sign_method_started?
            raise BaseAuthAdmissionCoordinator::Denied.new("authentication already started", code: "method_started")
          end

          nonce = SecureRandom.urlsafe_base64(32)
          flow = binding.sign_up_flows.create!(
            entry_method: provider, step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce), issued_at: now,
            expires_at: [binding.curfew_at, ceremony.expires_at].min,
          )
          flow.start_sign_up_social_callback!
          candidate =
            IdentitySocialCeremonyCandidateStore.store!(
              surface: "app", actor_ref: ceremony.sid_digest, session_ref: ceremony.sid_digest,
              transaction_id: ceremony.authorization_transaction_ref, operation: "signup", provider:,
              callback_result: callback, expires_at: ceremony.expires_at,
            )
          session[LOCATOR_KEY] = nonce
          session[BaseAppEmailRegistrationSession::SESSION_KEY] = {
            "phase" => "#{provider}_confirmation",
            "method" => provider,
            "sid_digest" => ceremony.sid_digest,
            "candidate_ref" => candidate.ref,
          }
          registration_confirmation_path(provider, sign_flow_query(flow))
        end
      end

      def accept_callback!(admitted, intent, &)
        BaseAppGoogleRegistrationAdmission.accept_callback!(
          admitted:, entry_ref: session[BaseFapiAuthAdmission::SESSION_KEY], intent:, &
        )
      end

      def registration_confirmation_path(provider, query)
        case provider
        when "google" then auth_app_sign_up_requirements_google_confirmation_path(query)
        when "apple" then auth_app_sign_up_requirements_apple_confirmation_path(query)
        else raise ArgumentError, "unsupported registration provider"
        end
      end

      def verify_provider_callback(provider)
        adapter =
          case provider
          when "google" then ExternalAuthentication::GoogleProviderAdapter
          when "apple" then ExternalAuthentication::AppleProviderAdapter
          else return
          end
        adapter.new(
          audience: ExternalAuthentication::ProviderRegistry.audience(provider),
        ).call(auth_hash: request.env["omniauth.auth"], verified_at: Time.current)
      end

      def complete_sign_in(admitted, principal)
        result = ClientAuthApiClient.new.call(
          operation: "social_authentication",
          attributes: {
            mth: principal.provider,
            piss: principal.issuer,
            idf: principal.subject,
            paud: principal.audience,
            prf: principal.verified_at.to_i,
          },
        )
        return unavailable if result.unavailable?
        return refuse unless result.verified?
        return render_social_account_not_found(principal.provider) if result.claims.fetch("result") == "not_active"
        return refuse unless result.claims.fetch("result") == "verified"

        accept_callback!(admitted, "login") do |ceremony, binding, now|
          flow = start_sign_in_method!(binding, ceremony, now, method: principal.provider, phase: "social_callback")
          flow.complete_sign_in!
          authentication_completion_path(
            ceremony,
            method: principal.provider, subject_ref: result.claims.fetch("sub"),
            authentication_epoch: result.claims.fetch("authentication_epoch"),
          )
        end
      end

      def unavailable
        request.session_options[:skip] = true
        render plain: "ソーシャル認証を利用できません。最初からやり直してください", status: :service_unavailable
      end

      # The provider account is verified but has no active Umaxica account. The page tells the user so
      # instead of the generic refusal, and leaves the ceremony intact so another method can be chosen.
      def render_social_account_not_found(provider)
        request.session_options[:skip] = true
        provider_name =
          case provider
          when "google" then "Google"
          when "apple" then "Apple"
          else raise ArgumentError, "unsupported sign-in provider"
          end
        render :not_found, status: :not_found, locals: { provider_name: }
      end

      def set_google_callback_headers
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Referrer-Policy"] = "no-referrer"
      end

      def refuse
        request.session_options[:skip] = true
        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end
    end
  end
end
