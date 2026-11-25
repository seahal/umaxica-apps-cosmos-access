# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailRegistrationAnswersController < ::ApplicationController
      include ::AuthCeremonySidCookie
      include ::BrowserNavigationRequest
      include ::JumpRtReturnVerification
      include ::BaseAppEmailRegistrationSession

      AUTHENTICATION_MODE = :open

      before_action :apply_registration_security_headers

      public

      def show
        return refuse unless document_navigation_request?
        return refuse if speculative_navigation_request?
        return verify_jump_return_rt! if jump_return_rt_request?

        names = URI.decode_www_form(request.query_string).map(&:first)
        return refuse unless names == ["h"]

        state = session[SESSION_KEY]
        return refuse unless state.is_a?(Hash) && state["phase"] == "awaiting_h2" &&
          state.fetch("method", "email") == registration_method

        auth_session = bound_auth_session(state)
        return refuse unless auth_session

        answer = BaseAppEmailRegistrationAnswerVerifier.new.verify_start_answer(
          token: params[:h],
          ceremony: state.fetch("ceremony"),
          method: registration_method,
        )
        with_live_authentication_admission!(@admission_binding) do |_binding, _transaction, locked_auth_session, _now|
          path =
            (answer.fetch("rsn") == "sign_in_instead") ? auth_app_sign_in_path : complete_registration(
              locked_auth_session,
              answer,
            )
          if path == auth_app_sign_in_path
            session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY] = session[BaseFapiAuthAdmission::SESSION_KEY]
          end
          session.delete(SESSION_KEY)
          redirect_to(path, status: :see_other)
        end
      rescue BaseAppEmailRegistrationAnswerVerifier::Invalid, ActiveRecord::RecordNotFound,
             BaseAuthAdmissionCoordinator::Denied, AuthCeremonySession::InvalidTransition, ArgumentError, KeyError
        refuse
      rescue BaseAppEmailRegistrationAnswerVerifier::Unavailable, ActiveRecord::ConnectionNotEstablished
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end

      private

      def registration_method = "email"

      def complete_registration(_auth_session, _completion) = auth_app_sign_in_path

      def apply_registration_security_headers
        response.set_header("Cache-Control", "private, no-store")
        response.set_header("Referrer-Policy", "no-referrer")
        request.content_security_policy =
          request.content_security_policy.clone.tap do |policy|
            policy.script_src(:none)
            policy.frame_ancestors(:none)
            policy.base_uri(:none)
            policy.form_action(:self)
          end
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end
    end
  end
end
