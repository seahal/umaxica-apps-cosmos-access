# typed: false
# frozen_string_literal: true

module Auth
  module App
    module Sign
      class OidcHandoffsController < ::ApplicationController
        include ::AppSignInEndedResponse
        include ::AuthAdmissionCurfewGate
        include ::AuthCeremonySidCookie
        include ::BrowserNavigationRequest

        AUTHENTICATION_MODE = :open

        before_action :apply_result_security_headers

        public

        def show
          return render_invalid unless document_navigation_request?
          return render_invalid if speculative_navigation_request?

          binding = current_result_binding
          return render_invalid unless binding

          auth_session = current_auth_session
          return render_invalid unless auth_session&.authentication_evidence_recorded? &&
            auth_session.status_id == AuthCeremonySession::STATUS_EVIDENCE_RECORDED

          subject = authentication_subject(auth_session)
          return render_invalid if subject.blank?

          auth_method = oidc_method(auth_session)
          return render_invalid unless auth_method

          transaction = binding.authorization_transaction
          return render_invalid unless auth_session.authorization_transaction_ref == transaction.transaction_id

          actor = Data.define(:public_id).new(subject)
          issuance =
            with_live_authentication_admission!(binding, ceremony_session_id: auth_session.id) do |_, _, ceremony, _|
              result = BaseAuthAdmissionCoordinator.register_result_and_issue!(
                surface: handoff_surface,
                login_challenge: transaction.login_challenge,
                actor:,
                session_ref: auth_session.sid_digest,
                auth_method:,
                acr: BaseAppFapiAuthenticationProfile::ASSURANCE.fetch(auth_method),
                authentication_event_at: auth_session.authentication_event_at,
                ceremony_session_ref: auth_session.sid_digest,
              )
              ceremony.complete!
              result
            end
          uri = URI.join(visa_origin, "/oidc/result")
          uri.query = URI.encode_www_form(
            result_ref: issuance.reference,
            transaction_ref: issuance.transaction.transaction_id,
          )
          delete_auth_ceremony_sid_cookie!
          reset_session
          redirect_to(uri.to_s, status: :see_other, allow_other_host: true)
        rescue Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError
          render plain: "認証サービスを利用できません。ログインを最初からやり直してください", status: :service_unavailable
        rescue BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound,
               AuthCeremonySession::InvalidTransition, ArgumentError, KeyError
          render_invalid
        end

        private

        def apply_result_security_headers
          response.headers["Cache-Control"] = "private, no-store"
          response.headers["Referrer-Policy"] = "no-referrer"
          policy = request.content_security_policy.clone
          policy.script_src(:none)
          policy.frame_ancestors(:none)
          policy.base_uri(:none)
          policy.form_action(:self)
          request.content_security_policy = policy
        end

        def current_result_binding
          reference = session[BaseFapiAuthAdmission::SESSION_KEY]
          return unless reference.is_a?(String) && reference.match?(AuthAdmissionBinding::REFERENCE_PATTERN)

          binding = BaseAuthAdmissionCoordinator.find_admission_binding!(surface: handoff_surface, reference:)
          return unless binding.purpose == "authentication_handoff" && binding.redeemed?
          return if binding.admitted_auth_ceremony_session_id.blank?

          auth_session = current_auth_session
          return unless auth_session&.id == binding.admitted_auth_ceremony_session_id

          binding
        end

        def current_auth_session
          raw_sid = read_auth_ceremony_sid_cookie
          return if raw_sid.blank?

          BaseAuthAdmissionCoordinator.ceremony_session_class(handoff_surface).find_active_by_raw_sid(raw_sid)
        end

        def handoff_surface = "app"

        def authentication_subject(auth_session) = auth_session.authentication_subject_ref

        def oidc_method(auth_session)
          BaseAppFapiAuthenticationProfile::OIDC_METHODS[auth_session.authentication_method]
        end

        def visa_origin = OidcIssuer.for_resource_type("client")

        def render_invalid
          return if handoff_surface == "app" && render_app_sign_in_expiry_refusal

          render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
        end
      end
    end
  end
end
