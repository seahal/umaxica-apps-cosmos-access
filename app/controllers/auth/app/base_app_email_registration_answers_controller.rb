# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseAppEmailRegistrationAnswersController < ::ApplicationController
      include ::AuthCeremonySidCookie
      include ::BrowserNavigationRequest
      include ::JumpRtReturnVerification
      include ::AuthAppSignFlowBinding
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

        state = awaiting_answer_state
        return refuse unless state

        auth_session = bound_auth_session(state)
        return refuse unless auth_session

        answer = BaseAppEmailRegistrationAnswerVerifier.new.verify_start_answer(
          token: params[:h],
          ceremony: state.fetch("ceremony"),
          method: registration_method,
        )
        # Governance refused the birthdate and created no account. The ceremony state is spent.
        return render_birthdate_ineligible if answer.fetch("rsn") == "ineligible"

        with_live_authentication_admission!(@admission_binding) do |binding, _transaction, locked_auth_session, now|
          unless finish_registration_flow(binding, now)
            next render_app_sign_in_ended
          end

          if answer.fetch("rsn") == "sign_in_instead"
            session.delete(LOCATOR_KEY)
            session.delete(SESSION_KEY)
            session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY] = session[BaseFapiAuthAdmission::SESSION_KEY]
            next redirect_to(auth_app_sign_in_path, status: :see_other)
          end

          redirect_to(complete_registration(locked_auth_session, answer), status: :see_other)
        end
      rescue BaseAppEmailRegistrationAnswerVerifier::Invalid, ActiveRecord::RecordNotFound,
             BaseAuthAdmissionCoordinator::Denied, AuthCeremonySession::InvalidTransition, ArgumentError, KeyError
        refuse
      rescue BaseAppEmailRegistrationAnswerVerifier::Unavailable, ActiveRecord::ConnectionNotEstablished
        render plain: "登録サービスを利用できません。最初からやり直してください", status: :service_unavailable
      end

      private

      def finish_registration_flow(binding, now)
        flow = binding.sign_up_flows.lock.find_by(
          entry_method: registration_method, status_id: ClientSignUpFlowStatus::GUARDRAIL_PENDING,
        )
        return false unless flow && flow.expires_at > now && flow.cycle_accessible?(now) &&
          sign_flow_locator_matches?(flow)

        flow.complete_auth_registration!
        true
      end

      def registration_method = "email"

      def complete_registration(auth_session, completion)
        authentication_completion_path(
          auth_session, method: registration_method, subject_ref: completion.fetch("sub"),
                        authentication_epoch: completion.fetch("aep"), session_key: SESSION_KEY,
        )
      end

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

      def awaiting_answer_state
        state = session[SESSION_KEY]
        state if state.is_a?(Hash) && state["phase"] == "awaiting_h2" && state["method"] == registration_method
      end

      def render_birthdate_ineligible
        session.delete(LOCATOR_KEY)
        session.delete(SESSION_KEY)
        render plain: t("sign.app.authentication.registration_birthdate_ineligible"),
               status: :unprocessable_content
      end

      def refuse
        return if render_app_sign_in_expiry_refusal

        render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
      end
    end
  end
end
