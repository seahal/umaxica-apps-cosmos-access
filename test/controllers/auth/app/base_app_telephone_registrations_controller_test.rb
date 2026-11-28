# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppTelephoneRegistrationsControllerTest < ActionController::TestCase
  include ActiveJob::TestHelper

  test "an admitted telephone registration requires Turnstile and consumes an SMS code before birthdate" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    state_key = BaseAppEmailRegistrationSession::SESSION_KEY
    fields = { telephone: "+819012345678", confirm_policy: "1" }
    challenge = { "cf-turnstile-response" => "fixture-challenge" }

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          assert_no_enqueued_jobs { post :create, params: fields }

          assert_response :unprocessable_content
          assert_nil session[state_key]

          TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
            Flipper.disable(:sign_up_available_app)
            assert_no_enqueued_jobs { post :create, params: fields.merge(challenge) }

            assert_response :service_unavailable
            Flipper.enable(:sign_up_available_app)

            assert_enqueued_jobs(1, only: Outbound::SmsDeliveryJob) { post :create, params: fields.merge(challenge) }

            assert_response :see_other
            assert_redirected_to auth_app_sign_up_requirements_telephone_otp_path
            get :show

            assert_response :ok
            assert_select ".cf-turnstile[data-action=signup_telephone_otp]", count: 1
            job = enqueued_jobs.find { |entry| entry.fetch(:job) == Outbound::SmsDeliveryJob }
            options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
            code = OutboundSensitivePayload.decrypt_sms_delivery(options.fetch(:encrypted_payload)).fetch(:otp_code)
            patch :update, params: challenge.merge(otp_code: code)

            assert_response :see_other
            assert_redirected_to auth_app_sign_up_requirements_telephone_birthdate_path
            assert_equal "telephone_verified", session.fetch(state_key).fetch("phase")
          end
        end
      end
    end
  end
end
