# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppEmailRegistrationsControllerTest < ActionController::TestCase
  include ActiveJob::TestHelper

  class UnavailableDestinationCounter
    def increment(key, _amount, **)
      key.include?("email_sustained") ? nil : 1
    end
  end

  test "a refused email enqueue does not advance the registration" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    registration_key = BaseAppEmailRegistrationSession::SESSION_KEY
    deliveries = [
      ->(*) { raise ActiveJob::EnqueueError, "fixture queue detail" },
      ->(*) { raise SolidQueue::Job::EnqueueError, "fixture queue detail" },
    ]

    deliveries.each do |delivery|
      binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
      session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
      messages = []
      enqueue_errors = []
      capture_enqueue_error =
        lambda do |event|
          job = event.payload.fetch(:job)
          enqueue_errors << (event.payload[:exception]&.last || job.enqueue_error&.message)
        end
      @controller.stub(:registration_auth_session, ceremony) do
        BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
          BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
            TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
              OtpMailDeliveryJob.queue_adapter.stub(:enqueue, delivery) do
                Rails.logger.stub(:info, ->(message = nil, &) { messages << message }) do
                  ActiveSupport::Notifications.subscribed(capture_enqueue_error, "enqueue.active_job") do
                    assert_no_enqueued_jobs do
                      post :create, params: {
                        :email => "signup-#{SecureRandom.hex(8)}@example.test",
                        :confirm_policy => "1",
                        "cf-turnstile-response" => "fixture-challenge",
                      }
                    end
                  end
                end
              end
            end
          end
        end
      end

      assert_response :service_unavailable
      assert_nil response.location
      assert_nil session[registration_key]
      assert_equal(
        [JitLogEvent.format("email.signup_otp_delivery_refused", reason: "queue_unavailable")],
        messages.grep(/email\.signup_otp_delivery_refused/),
      )
      assert_no_match(/fixture queue detail/, response.body)
      assert_not_includes enqueue_errors, "fixture queue detail"
    end
  end

  test "the accepted email OTP advances the current Auth ceremony to birthdate" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    admission_key = BaseFapiAuthAdmission::SESSION_KEY
    session[admission_key] = binding.entry_ref

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          email = "signup-#{SecureRandom.hex(8)}@example.test"
          fields = { email:, confirm_policy: "1" }
          assert_no_enqueued_jobs do
            post :create, params: fields

            assert_response :unprocessable_content
            assert_nil session[BaseAppEmailRegistrationSession::SESSION_KEY]
          end

          challenge = { "cf-turnstile-response" => "fixture-challenge" }

          Rails.configuration.x.rate_limit.fetch(:store).with(UnavailableDestinationCounter.new) do
            assert_no_enqueued_jobs do
              post :create, params: fields.merge(challenge)

              assert_response :service_unavailable
              assert_nil session[BaseAppEmailRegistrationSession::SESSION_KEY]
            end
          end

          TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => false, "unavailable" => true }) do
            assert_no_enqueued_jobs do
              post :create, params: fields.merge(challenge)

              assert_response :unprocessable_content
            end
          end

          TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
            assert_enqueued_jobs 1 do
              post :create, params: fields.merge(challenge)
            end
          end

          assert_redirected_to auth_app_sign_up_requirements_email_otp_path
          get :show

          assert_response :ok
          script_policy = response.headers.fetch("Content-Security-Policy").match(/script-src [^;]+/).to_s

          assert_equal "script-src 'self' https://challenges.cloudflare.com", script_policy
          assert_select ".cf-turnstile", count: 1
          assert_select ".auth-app-description", text: I18n.t("sign.app.registration.email.edit.code_instructions")
          assert_select "form.auth-app-fields[method=post]" do
            assert_select ".cf-turnstile[data-action=signup_email_otp]"
            assert_select "button[name=_method][value=patch]"
            assert_select "button[formnovalidate]:not([name=_method])"
            assert_select "input[name=_method]", count: 0
          end

          assert_no_enqueued_jobs do
            post :create

            assert_response :unprocessable_content
          end

          otp_ref = session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("otp_ref")
          ClientEmailCeremonyTransaction.find_by!(transaction_id: otp_ref).update_column(:updated_at, 31.seconds.ago)
          verify_challenge =
            lambda do |expected_action:, **|
              assert_equal "signup_email_otp", expected_action
              { "success" => true }
            end

          TurnstileVerifierStub.stub(:verify_for_ceremony, verify_challenge) do
            assert_enqueued_jobs 1 do
              post :create, params: challenge
            end
          end

          assert_redirected_to auth_app_sign_up_requirements_email_otp_path
          job = enqueued_jobs.reverse.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
          mailer_options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
          code = OutboundSensitivePayload.decrypt_email_otp(mailer_options.fetch(:params).fetch(:encrypted_hotp_token))

          patch :update, params: { otp_code: code }

          assert_response :unprocessable_content
          assert_equal "email_otp", session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY).fetch("phase")

          TurnstileVerifierStub.stub(:verify_for_ceremony, verify_challenge) do
            patch :update, params: { otp_code: code }.merge(challenge)
          end

          assert_redirected_to auth_app_sign_up_requirements_email_birthdate_path
          state = session.fetch(BaseAppEmailRegistrationSession::SESSION_KEY)

          assert_equal "email_verified", state.fetch("phase")
          assert_kind_of Integer, state.fetch("proved_at")
          assert_not state.key?("otp_ref")
        end
      end
    end
  end
end
