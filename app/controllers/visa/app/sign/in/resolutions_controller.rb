# frozen_string_literal: true

module Visa
  module App
    module Sign
      module In
        class ResolutionsController < ::Visa::App::AuthorityController
          include ::BaseFapiAuthorizationResult
          include ::BrowserCeremonyHistoryCheck

          class InvalidRequest < StandardError; end

          SELECTION_PATTERN = /\A[0-9a-f]{64}\z/
          Finalizer = Visa::App::OidcAuthorizationResultFinalizer

          AUTHENTICATION_MODE = :open
          declare_authentication_mode! :open

          layout false

          skip_before_action :normalize_visa_browser_region!, raise: false
          before_action :apply_resolution_security_headers
          before_action :load_pending_authorization!, unless: :ceremony_history_check?

          rescue_from InvalidRequest,
                      BaseAuthAdmissionCoordinator::Denied,
                      Visa::App::OidcAuthorizationResultFinalizer::Refused,
                      with: :render_invalid_resolution
          rescue_from Finalizer::Superseded, with: :render_superseded_resolution
          rescue_from ActiveRecord::ActiveRecordError, with: :render_resolution_unavailable

          public

          def show
            return verify_resolution_history if ceremony_history_check?

            render_resolution
          end

          def create
            selections = request.request_parameters.fetch("sessions", [])
            unless selections.is_a?(Array) && selections.size <= ClientToken::MAX_TOTAL_SESSIONS_PER_USER &&
                selections.all? { |value| value.is_a?(String) && SELECTION_PATTERN.match?(value) } &&
                selections.uniq == selections
              raise InvalidRequest
            end

            choices = available_selections(Finalizer.preview!(**resolution_arguments))
            selected_session_refs = selections.map { |value| choices.fetch(value).public_id }
            finalized = Finalizer.continue!(**resolution_arguments, selected_session_refs:)
            response.headers["Referrer-Policy"] = "no-referrer"
            redirect_completed_base_authorization(@resolution_transaction, finalized)
          rescue Finalizer::Superseded
            raise
          rescue Finalizer::Refused, KeyError
            render_resolution(
              status: :unprocessable_content,
              error: t("visa.app.sign.in.resolution.selection_unavailable"),
            )
          end

          def destroy
            Finalizer.cancel!(**resolution_arguments)
            response.headers["Referrer-Policy"] = "no-referrer"
            redirect_to(
              authorization_callback_location(@resolution_transaction, error: "access_denied"),
              status: :see_other,
              allow_other_host: true,
            )
          end

          private

          def verify_resolution_history
            verify_ceremony_history do
              reference = request.headers["X-Cosmos-Ceremony-Reference"]
              next unless reference.is_a?(String) && PUBLIC_ID_PATTERN.match?(reference)

              transaction = ClientOidcAuthorizationTransaction.includes(:par_context).find_by(
                transaction_id: reference, surface: result_surface,
              )
              next unless transaction && trusted_callback?(transaction)

              binding = validate_base_result_browser_binding!(transaction)
              BrowserCeremonyHistoryValue.visa(transaction:, binding:)
            end
          end

          def apply_resolution_security_headers
            apply_result_security_headers
            # A same-origin form must send its Origin for Rails forgery protection.
            response.headers["Referrer-Policy"] = "same-origin"
          end

          def load_pending_authorization!
            browser_values = resolution_browser_values
            reference = browser_values["transaction_ref"]
            raise InvalidRequest unless reference.is_a?(String) && PUBLIC_ID_PATTERN.match?(reference)

            region = browser_values["ri"]
            raise InvalidRequest if browser_values.key?("ri") && RequestContextContract.allowed_regions.exclude?(region)
            raise InvalidRequest if browser_values.key?("lx") && %w(en ja).exclude?(browser_values["lx"])

            model = OidcAuthorizationTransactionCoordinator.model_for(result_surface)
            @resolution_transaction = model.includes(:par_context)
              .find_by(transaction_id: reference, surface: result_surface)
            raise InvalidRequest unless @resolution_transaction

            if @resolution_transaction.canceled?
              raise InvalidRequest unless trusted_callback_destination?(@resolution_transaction)
            else
              raise InvalidRequest unless trusted_callback?(@resolution_transaction)
            end

            @resolution_binding = validate_base_result_browser_binding!(@resolution_transaction)
            if ClientOidcSessionResolution.superseded?(
              transaction: @resolution_transaction, binding: @resolution_binding,
            )
              return render_superseded_resolution
            end
            raise InvalidRequest if @resolution_transaction.canceled?

            @resolution_form_values = browser_values.slice("transaction_ref", "ri", "lx")
          end

          def allow_resolution_callback!
            callback = URI.parse(@resolution_transaction.redirect_uri)
            callback.query = nil
            policy = request.content_security_policy.clone
            policy.form_action(:self, callback.to_s)
            request.content_security_policy = policy
          end

          def resolution_browser_values
            raise InvalidRequest if request.head?

            return resolution_query_values if action_name == "show"

            raise InvalidRequest unless request.query_string.empty? && !speculative_navigation_request?

            request.request_parameters
          end

          def resolution_query_values
            raise InvalidRequest unless document_navigation_request? && !speculative_navigation_request?
            raise InvalidRequest if request.query_string.bytesize > MAX_QUERY_BYTES

            pairs = URI.decode_www_form(request.query_string)
            keys = pairs.map(&:first)
            raise InvalidRequest unless keys.uniq == keys && (keys - %w(transaction_ref ri lx)).empty?

            pairs.to_h
          rescue ArgumentError, EncodingError
            raise InvalidRequest
          end

          def resolution_arguments
            { transaction: @resolution_transaction, binding: @resolution_binding, current_root: current_session }
          end

          # The finalizer reads newest first to bound its capacity check; people read the choices
          # oldest first, so the numbered list follows creation time.
          def available_selections(pending)
            pending.sessions.sort_by { |session| [session.created_at, session.public_id] }.index_by do |session|
              Digest::SHA256.hexdigest("#{@resolution_transaction.transaction_id}:#{session.public_id}")
            end
          end

          def render_resolution(status: :ok, error: nil)
            pending = Finalizer.preview!(**resolution_arguments)
            allow_resolution_callback!
            @history_snapshot = BrowserCeremonyHistoryValue.visa(
              transaction: @resolution_transaction, binding: @resolution_binding,
            )
            render :show,
                   locals: { pending:,
                             choices: available_selections(pending),
                             resolution_path:,
                             form_values: @resolution_form_values,
                             error:, },
                   status:
          end

          def render_invalid_resolution
            render plain: t("visa.app.sign.in.resolution.invalid"), status: :bad_request
          end

          def render_superseded_resolution
            render plain: t("visa.app.sign.in.resolution.superseded"), status: :gone
          end

          def render_resolution_unavailable(error)
            Rails.logger.error(
              JitLogEvent.format(
                "visa.oidc.session_resolution.unavailable",
                error_class: error.class.name,
              ),
            )
            render plain: t("visa.app.sign.in.resolution.unavailable"), status: :service_unavailable
          end

          def result_surface = "app"

          def resolution_path = visa_app_sign_in_resolution_path
        end
      end
    end
  end
end
