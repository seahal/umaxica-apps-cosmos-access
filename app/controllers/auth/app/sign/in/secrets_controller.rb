# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      module In
        class SecretsController < ::ApplicationController
          include ::RegisteredRpFormTargets
          include ::AppSignInEndedResponse
          include ::AuthCeremonySidCookie
          include ::BaseAppEmailRegistrationSession
          include ::BrowserNavigationRequest
          include ::MinimumResponseBudget
          include ::RateLimit
          include ::TurnstilePageProps

          AUTHENTICATION_MODE = :open
          TURNSTILE_ACTION = "signin_secret"

          before_action :start_minimum_response_budget, only: :create
          after_action :enforce_minimum_response_budget, only: :create
          before_action :set_secret_headers
          before_action :require_secret_admission

          rate_limit to: 5, within: 1.minute, by: -> { request.remote_ip },
                     scope: "auth_app_sign_in", name: "secret_ip_burst", store: required_rate_limit_store,
                     only: :create, with: -> { render_rate_limited(retry_after: 60) }
          rate_limit to: 20, within: 15.minutes, by: -> { request.remote_ip },
                     scope: "auth_app_sign_in", name: "secret_ip_sustained", store: required_rate_limit_store,
                     only: :create, with: -> { render_rate_limited(retry_after: 900) }
          rate_limit to: 5, within: 1.minute, by: -> { identifier_rate_limit_key },
                     scope: "auth_app_sign_in", name: "secret_identifier_burst", store: required_rate_limit_store,
                     only: :create, with: -> { render_rate_limited(retry_after: 60) }

          rescue_from BaseAuthAdmissionCoordinator::Denied, AuthCeremonySession::InvalidTransition,
                      ActiveRecord::RecordNotFound, with: :refuse
          rescue_from JitSecurityJwtRegistry::ConfigurationError, ActiveRecord::ConnectionNotEstablished,
                      RateLimit::CounterUnavailable, Umaxica::Valkey::Unavailable,
                      Umaxica::Valkey::OperationError, with: :unavailable

          public

          def new
            return refuse unless document_navigation_request? && !speculative_navigation_request?

            render :new, layout: false, locals: { presenter: secret_presenter(error: false) }
          end

          def create
            return refuse unless valid_input? && turnstile_verified?

            require_live_authentication_admission!(@admission_binding)
            result = ClientAuthApiClient.new.call(
              operation: "secret_authentication",
              attributes: {
                identifier: selected_identifier,
                secret: params[:secret],
                authorization_ref: @auth_session.authorization_transaction_ref,
                ceremony_id: @auth_session.id,
              },
            )
            return unavailable if result.unavailable?
            return refuse unless result.verified? && result.claims.fetch("result") == "verified"

            with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, ceremony, _now|
              ceremony.record_authentication_evidence!(
                method: "secret", subject_ref: result.claims.fetch("sub"),
                authentication_epoch: result.claims.fetch("authentication_epoch"),
              )
              redirect_to(auth_app_sign_oidc_handoff_path, status: :see_other)
            end
          end

          private

          def require_secret_admission
            return unavailable unless SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_in").available?

            @auth_session = registration_auth_session
            return render_app_sign_in_ended unless @auth_session && !@auth_session.authentication_evidence_recorded? &&
              AppSignInPageBindingValue.matches?(session, params[:ceremony])

            binding = BaseAuthAdmissionCoordinator.find_admission_binding!(
              surface: "app", reference: session[BaseFapiAuthAdmission::SESSION_KEY],
            )
            @admission_binding = binding
            return refuse unless AuthEntryIntentResolver.allows?(
              binding, target: "sign_in",
                       registration_sign_in_ref: session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY],
            )

            @turnstile_cdata = Digest::SHA256.hexdigest(@auth_session.authorization_transaction_ref)
            @turnstile_site_key = turnstile_visible_props.fetch(:site_key)
          end

          def valid_input?
            secret = params.fetch(:secret, nil)
            identifier_rate_limit_key != "invalid:#{request.remote_ip}" &&
              secret.is_a?(String) && secret.match?(/\A[1-9A-HJ-NP-Za-km-z]{32}\z/)
          end

          def selected_identifier
            case params[:identifier_type]
            when "email" then params[:email]
            when "telephone" then params[:telephone]
            end
          end

          def identifier_rate_limit_key
            value = selected_identifier
            if value.is_a?(String) && value.valid_encoding? && value.bytesize.between?(1, 320) && value.exclude?("\0")
              digest =
                case params[:identifier_type]
                when "email" then IdentifierBlindIndex.bidx_for_email(value, realm: :app)
                when "telephone" then IdentifierBlindIndex.bidx_for_telephone(value, realm: :app)
                end
              return digest if digest
            end

            "invalid:#{request.remote_ip}"
          end

          def turnstile_verified?
            token = request.request_parameters["cf-turnstile-response"]
            return false unless token.is_a?(String) && token.bytesize.between?(1, 2_048)

            Turnstile::VerifierFactory.current.verify_for_ceremony(
              token:, remote_ip: request.remote_ip, mode: :visible, ceremony_id: @auth_session.id.to_s,
              expected_action: TURNSTILE_ACTION, expected_hostname: request.host, expected_cdata: @turnstile_cdata,
            )["success"] == true
          end

          def set_secret_headers
            response.set_header("Cache-Control", "private, no-store")
            response.set_header("Referrer-Policy", "same-origin")
            request.content_security_policy =
              request.content_security_policy.clone.tap do |policy|
                policy.script_src("https://challenges.cloudflare.com")
                policy.frame_ancestors(:none)
                policy.base_uri(:none)
                policy.form_action(
                  :self, *oidc_cancellation_form_origins("client"),
                  JumpRtSurface.return_origin("BASE_APP"),
                )
              end
          end

          def refuse
            return if render_app_sign_in_expiry_refusal

            if @turnstile_site_key
              return render(
                :new,
                layout: false,
                status: :unprocessable_content,
                locals: { presenter: secret_presenter(error: true) },
              )
            end

            render plain: t("sign.app.authentication.operation_unavailable"), status: :unprocessable_content
          end

          def secret_presenter(error:)
            Auth::App::Sign::In::SecretPresenter.new(
              view_context:,
              ceremony: AppSignInPageBindingValue.parameters(session),
              error:,
              identifier_type: (params[:identifier_type] if error),
              identifier: (selected_identifier if error),
              turnstile_action: TURNSTILE_ACTION,
              turnstile_site_key: @turnstile_site_key,
              turnstile_cdata: @turnstile_cdata,
            )
          end

          def unavailable
            render plain: "認証サービスを利用できません。最初からやり直してください", status: :service_unavailable
          end
        end
      end
    end
  end
end
