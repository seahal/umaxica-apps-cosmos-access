# frozen_string_literal: true

module Auth
  module App
    module Verification
      module Registration
        class TotpsController < ::ApplicationController
          include ::BrowserNavigationRequest
          include ::RateLimit
          include ::DefaultNoStore
          include ::FqdnAvailabilityGate
          include ::SignEntryClassification

          sign_entry_classification! :excluded, reason: "Base-authorized first Step-Up credential registration"

          AUTHENTICATION_MODE = :open
          SESSION_KEY = :first_totp_enrollment_browser_key

          prepend_before_action :enforce_fqdn_availability!
          prepend_before_action :apply_default_no_store
          before_action :ceremony_headers
          before_action :require_ceremony_csrf!, only: %i(create update cancel)
          before_action :load_enrollment, only: %i(show update)
          rate_limit(
            to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
            by: -> { request.remote_ip }, store: required_rate_limit_store, only: %i(create update cancel),
            with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
            scope: "auth_app_first_totp_enrollment", name: "ip_burst",
          )
          rescue_from RateLimit::CounterUnavailable, ActiveRecord::ConnectionNotEstablished,
                      with: :unavailable

          public

          def show
            render :show, layout: false
          end

          def new
            return head :forbidden unless document_navigation_request? && !speculative_navigation_request?
            return head :bad_request unless valid_reference?

            render :new, layout: false
          end

          def create
            return head :bad_request unless valid_reference?

            reference = params[:attempt_ref]
            browser_id = session.id.to_s
            return head :forbidden if browser_id.empty?

            # Replaying the same Rails form must recover the same admission even if
            # Access lost the peer response before it could persist the setup key.
            key = Rails.application.key_generator.generate_key("first-totp-browser-binding-v1", 32)
            browser_key = Base64.urlsafe_encode64(
              OpenSSL::HMAC.digest("SHA256", key, "#{browser_id}:#{reference}"), padding: false,
            )
            ceremony = Digest::SHA256.hexdigest(browser_key)
            return head :forbidden if verified_attempt?(browser_key)

            flow = (params[:flow] == "addition") ? "addition" : "first"
            result = ClientAuthApiClient.new.call(
              operation: (flow == "addition") ? "settings_totp_admission" : "first_method_admission",
              attributes: admission_attributes(reference:, ceremony:, flow:),
            )
            return unavailable if result.unavailable?
            return head :forbidden unless result.verified?

            accepted =
              OpBaseAppRecord.connected_to(role: :writing) do
                enrollment = ClientFirstTotpEnrollment.issue!(
                  browser_key:, reference:, ceremony:, subject: result.claims.fetch("sub"),
                  expires_at: Time.zone.at(result.claims.fetch("deadline")), flow:,
                )
                enrollment.live?(now: OpBaseAppRecord.database_now) && enrollment.pending?
              end
            return head :forbidden unless accepted

            session[SESSION_KEY] = browser_key
            redirect_to(auth_app_verification_registration_totp_path(ri: params[:ri]), status: :see_other)
          end

          def update
            outcome = OpBaseAppRecord.connected_to(role: :writing) { @enrollment.confirm_code!(params[:otp_code]) }
            return head :forbidden if outcome == :unavailable
            return render :show, layout: false, status: :unprocessable_content if outcome == :invalid_code

            return complete(@enrollment.data.fetch("result_ref")) if @enrollment.status == "submitted"

            result = ClientAuthApiClient.new.call(operation: candidate_operation, attributes: candidate_attributes)
            return unavailable if result.unavailable?
            return head :forbidden unless result.verified?

            reference = result.claims.fetch("result_ref")
            stored = OpBaseAppRecord.connected_to(role: :writing) { @enrollment.acknowledge!(reference) }
            return head :forbidden unless stored

            complete(reference)
          end

          def cancel
            key = session.delete(SESSION_KEY)
            if key.nil?
              # Cancelling from the admission page happens before an enrollment is bound to this browser.
              return head :bad_request unless valid_reference?
            else
              return head :forbidden unless key.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(key)

              OpBaseAppRecord.connected_to(role: :writing) do
                ClientFirstTotpEnrollment.where(browser_digest: Digest::SHA256.hexdigest(key)).destroy_all
              end
            end

            location = URI.join(JumpRtSurface.return_origin("BASE_APP"), "/identity/totp/enrollment/completion")
            location.query = { error: "access_denied", ri: params[:ri] }.compact.to_query
            redirect_to(location.to_s, allow_other_host: true, status: :see_other)
          end

          private

          def require_ceremony_csrf!
            handle_unverified_request if protect_against_forgery? && !any_authenticity_token_valid?
          end

          def valid_reference?
            params[:attempt_ref].is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(params[:attempt_ref])
          end

          def verified_attempt?(browser_key)
            digest = Digest::SHA256.hexdigest(browser_key)
            OpBaseAppRecord.connected_to(role: :writing) do
              enrollment = ClientFirstTotpEnrollment.find_by(browser_digest: digest)
              enrollment.present? && !enrollment.pending?
            end
          end

          def admission_attributes(reference:, ceremony:, flow:)
            attributes = { attempt_ref: reference, cer: ceremony }
            return attributes if flow == "addition"

            attributes.merge(method: "totp")
          end

          def candidate_operation
            (@enrollment.data["flow"] == "addition") ? "settings_totp_candidate" : "first_totp_candidate"
          end

          def candidate_attributes
            @enrollment.data.slice("attempt_ref", "cer", "sub", "totp_seed", "totp_at")
          end

          def complete(reference)
            location = URI.join(JumpRtSurface.return_origin("BASE_APP"), "/identity/totp/enrollment/completion")
            location.query = { result_ref: reference, ri: params[:ri] }.compact.to_query
            redirect_to(location.to_s, allow_other_host: true, status: :see_other)
          end

          def load_enrollment
            key = session[SESSION_KEY]
            return head :forbidden unless key.is_a?(String) && /\A[A-Za-z0-9_-]{43}\z/.match?(key)

            OpBaseAppRecord.connected_to(role: :writing) do
              @enrollment = ClientFirstTotpEnrollment.find_by(browser_digest: Digest::SHA256.hexdigest(key))
              head :forbidden unless @enrollment&.live?(now: OpBaseAppRecord.database_now)
            end
          end

          def ceremony_headers
            response.headers["Cache-Control"] = "private, no-store"
            response.headers["Referrer-Policy"] = "same-origin"
            policy = request.content_security_policy.clone
            policy.form_action(:self, JumpRtSurface.return_origin("BASE_APP"))
            request.content_security_policy = policy
          end

          def unavailable
            head :service_unavailable
          end
        end
      end
    end
  end
end
