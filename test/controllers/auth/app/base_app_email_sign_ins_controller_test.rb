# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppEmailSignInsControllerTest < ActionController::TestCase
  include ActiveJob::TestHelper

  # Stands in for an unreachable Valkey: RedisCacheStore swallows the error and answers nil.
  class UnreachableCounter
    def increment(*, **) = nil
  end

  test "queue failure and an unknown email both redirect to the OTP form without authenticating" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    enqueue_calls = 0
    unavailable =
      lambda do |*|
        enqueue_calls += 1
        raise SolidQueue::Job::EnqueueError, "unavailable"
      end
    email = "fixture-#{SecureRandom.hex(8)}@example.test"

    [PublicId.generate, nil].each do |contact|
      session.delete(Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY)
      binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
      session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
      claims = contact ? { "result" => "deliverable", "contact_ref" => contact } : { "result" => "not_active" }
      api = Minitest::Mock.new
      api.expect(
        :call, ClientAuthApiClient::Result.new(status: :verified, claims:, reason: nil),
        operation: "email_authentication_lookup", attributes: { email: },
      )
      @controller.stub(:registration_auth_session, ceremony) do
        BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
          BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
            ClientAuthApiClient.stub(:new, -> { api }) do
              TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
                OtpMailDeliveryJob.queue_adapter.stub(:enqueue, unavailable) do
                  fields = AppSignInPageBindingValue.parameters(session).merge(
                    "email" => email, "cf-turnstile-response" => "fixture-challenge",
                  )
                  post :create, params: fields

                  assert_response :see_other
                  assert_redirected_to edit_auth_app_sign_in_email_path(AppSignInPageBindingValue.parameters(session))
                  assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
                end
              end
            end
          end
        end
      end
      api.verify
    end

    assert_equal 2, enqueue_calls
  end

  test "a confirmed email OTP and matching Governance result continue to the OIDC handoff" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    subject = PublicId.generate
    contact = PublicId.generate
    operations = []
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      operations << [operation, attributes]
      claims =
        if operation == "email_authentication_lookup"
          { "result" => "deliverable", "contact_ref" => contact }
        else
          { "result" => "verified", "sub" => subject, "authentication_epoch" => 0 }
        end
      ClientAuthApiClient::Result.new(status: :verified, claims:, reason: nil)
    end

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          ClientAuthApiClient.stub(:new, -> { api }) do
            TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
              challenge = AppSignInPageBindingValue.parameters(session).merge(
                "cf-turnstile-response" => "fixture-challenge",
              )
              email = "fixture-#{SecureRandom.hex(8)}@example.test"
              Flipper.disable(:sign_in_available_app)
              assert_no_enqueued_jobs { post :create, params: challenge.merge(email:) }

              assert_response :service_unavailable
              Flipper.enable(:sign_in_available_app)

              post :create, params: challenge.merge(email:)

              assert_response :see_other
              assert_redirected_to edit_auth_app_sign_in_email_path(AppSignInPageBindingValue.parameters(session))
              job = enqueued_jobs.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
              options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
              code = OutboundSensitivePayload.decrypt_email_otp(options.fetch(:params).fetch(:encrypted_hotp_token))
              patch :update, params: challenge.merge(otp_code: code)

              assert_response :see_other
              assert_redirected_to auth_app_sign_oidc_handoff_path
              assert_equal "email", ceremony.reload.authentication_method
              assert_equal subject, ceremony.authentication_subject_ref
              assert_equal "email_authentication_commit", operations.last.first
              assert_equal contact, operations.last.last.fetch(:contact_ref)
            end
          end
        end
      end
    end
  end

  test "an unreachable rate-limit counter refuses OTP issuance with 503 before any lookup" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    operations = []
    api = Object.new
    api.define_singleton_method(:call) { |operation:, **| operations << operation }
    input = AppSignInPageBindingValue.parameters(session).merge(
      "email" => "fixture-#{SecureRandom.hex(8)}@example.test", "cf-turnstile-response" => "fixture-challenge",
    )

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          ClientAuthApiClient.stub(:new, -> { api }) do
            TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
              Rails.configuration.x.rate_limit.fetch(:store).with(UnreachableCounter.new) do
                assert_no_enqueued_jobs { post :create, params: input }
              end
            end
          end
        end
      end
    end

    assert_response :service_unavailable
    assert_empty operations
    assert_nil session[Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY]
  end
end
