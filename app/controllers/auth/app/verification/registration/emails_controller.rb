# frozen_string_literal: true

module Auth
  module App
    module Verification
      module Registration
        class EmailsController < ::ApplicationController
          include ::BrowserNavigationRequest
          include ::RateLimit
          include ::DefaultNoStore
          include ::FqdnAvailabilityGate
          include ::SignEntryClassification

          sign_entry_classification! :excluded, reason: "Base-authorized first Step-Up credential registration"

          AUTHENTICATION_MODE = :open
          STATE = :first_step_up_email

          prepend_before_action :enforce_fqdn_availability!
          prepend_before_action :apply_default_no_store
          before_action :protect_response
          before_action :require_form_token, only: %i(create redeliver update cancel)
          rate_limit(
            to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
            by: -> { request.remote_ip }, store: required_rate_limit_store,
            with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
            scope: "auth_app_first_email", name: "ip_burst",
          )
          rescue_from FirstEmailEnrollmentChallenge::RetryLater, with: :retry_later
          rescue_from FirstEmailEnrollmentChallenge::Unavailable, RateLimit::CounterUnavailable, with: :unavailable
          rescue_from EmailCeremonyOtp::ResendLimitReached, with: :resend_limit_reached
          rescue_from EmailCeremonyOtp::ResendCoolingDown, with: :retry_later

          public

          def new
            return head :bad_request unless document_navigation_request? && !speculative_navigation_request? &&
              valid_reference?(params[:attempt_ref])

            render :new, layout: false
          end

          def edit
            @active_state = active_state
            return head :forbidden unless @active_state

            render :edit, layout: false
          end

          def redeliver
            state = active_state
            @active_state = state
            return head :forbidden unless state && state.fetch("reference") == params[:attempt_ref]

            transaction = FirstEmailEnrollmentChallenge.issue!(
              actor_ref: state.fetch("subject"), ceremony: state.fetch("ceremony"),
              reference: state.fetch("reference"), email: state.fetch("email"),
              expires_at: Time.zone.at(state.fetch("deadline")),
            )
            return head :forbidden unless transaction == state.fetch("transaction")

            redirect_to(edit_auth_app_verification_registration_email_path(ri: params[:ri]), status: :see_other)
          end

          def create
            reference = params[:attempt_ref]
            return head :bad_request unless valid_reference?(reference) && params[:email].is_a?(String)

            email = IdentifierBlindIndex.normalize_email(params[:email])
            return render :new, layout: false, status: :unprocessable_content unless email&.bytesize&.between?(3, 254)

            state = active_state
            if state && state.fetch("reference") == reference
              return head :conflict unless state.fetch("email") == email

              return redirect_to(
                edit_auth_app_verification_registration_email_path(ri: params[:ri]),
                status: :see_other,
              )
            end
            browser_id = session.id.to_s
            return head :forbidden if browser_id.empty?

            # A lost peer or queue response can be retried by the same browser with the same admission.
            key = Rails.application.key_generator.generate_key("first-email-browser-binding-v1", 32)
            ceremony = OpenSSL::HMAC.hexdigest("SHA256", key, "#{browser_id}:#{reference}")
            state = {
              "reference" => reference,
              "email" => email,
              "ceremony" => ceremony,
              "flow" => (params[:flow] == "addition") ? "addition" : "first_method",
            }
            admit_and_send_code(state)
          end

          def update
            state = active_state
            return head :forbidden unless state

            unless FirstEmailEnrollmentChallenge.verified?(state:, code: params[:otp_code])
              @active_state = state
              return render :edit, layout: false, status: :unprocessable_content
            end

            result = ClientAuthApiClient.new.call(
              operation: (state["flow"] == "addition") ? "settings_email_candidate" : "first_email_candidate",
              attributes: { attempt_ref: state.fetch("reference"),
                            cer: state.fetch("ceremony"),
                            sub: state.fetch("subject"),
                            email: state.fetch("email"), },
            )
            return unavailable if result.unavailable?
            return head :forbidden unless result.verified?

            target = URI.join(JumpRtSurface.return_origin("BASE_APP"), "/identity/email/enrollment/completion")
            target.query = { result_ref: result.claims.fetch("result_ref"), ri: params[:ri] }.compact.to_query
            session.delete(STATE)
            redirect_to(target.to_s, allow_other_host: true, status: :see_other)
          end

          def cancel
            # Cancelling from the admission page happens before browser state exists.
            state = session.delete(STATE)
            return head :bad_request if state.nil? && !valid_reference?(params[:attempt_ref])

            target = URI.join(JumpRtSurface.return_origin("BASE_APP"), "/identity/email/enrollment/completion")
            target.query = { error: "access_denied", ri: params[:ri] }.compact.to_query
            redirect_to(target.to_s, allow_other_host: true, status: :see_other)
          end

          private

          def admit_and_send_code(state)
            addition = state.fetch("flow") == "addition"
            attributes = { attempt_ref: state.fetch("reference"), cer: state.fetch("ceremony") }
            attributes[:method] = "email" unless addition
            operation = addition ? "settings_email_admission" : "first_method_admission"
            result = ClientAuthApiClient.new.call(operation:, attributes:)
            return unavailable if result.unavailable?
            return head :forbidden unless result.verified?

            deadline = result.claims.fetch("deadline")
            subject = result.claims.fetch("sub")
            transaction = FirstEmailEnrollmentChallenge.issue!(
              actor_ref: subject, ceremony: state.fetch("ceremony"), reference: state.fetch("reference"),
              email: state.fetch("email"), expires_at: Time.zone.at(deadline),
            )
            session[STATE] = state.merge("subject" => subject, "deadline" => deadline, "transaction" => transaction)
            redirect_to(edit_auth_app_verification_registration_email_path(ri: params[:ri]), status: :see_other)
          end

          def valid_reference?(reference) = reference.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(reference)

          def active_state
            state = session[STATE]
            state if state && state.fetch("deadline") > Time.current.to_i
          end

          def protect_response
            response.headers["Cache-Control"] = "private, no-store"
            response.headers["Referrer-Policy"] = "same-origin"
            policy = request.content_security_policy.clone
            policy.form_action(:self, JumpRtSurface.return_origin("BASE_APP"))
            policy.frame_ancestors(:none)
            policy.base_uri(:none)
            request.content_security_policy = policy
          end

          def require_form_token
            handle_unverified_request if protect_against_forgery? && !any_authenticity_token_valid?
          end

          def retry_later
            render_rate_limited(retry_after: ContactOtpTimingValue::SEND_COOLDOWN.to_i)
          end

          def resend_limit_reached
            @resend_limit_reached = true
            @error_message = t("otp.resend.limit_reached")
            render :edit, layout: false, status: :unprocessable_content
          end

          def unavailable
            render plain: t("sign.app.authentication.operation_unavailable"), status: :service_unavailable
          end
        end
      end
    end
  end
end
