# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppTelephoneRegistrationsControllerTest < ActionController::TestCase
  include ActiveJob::TestHelper

  self.fixture_table_names = []

  test "an old signed telephone OTP page is gone after cancellation clears the browser session" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    flow = binding.sign_up_flows.create!(
      entry_method: "telephone", step: "start", nonce_digest: Digest::SHA256.hexdigest(SecureRandom.urlsafe_base64(32)),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    fb = SignFlowBindingCodec.encode(flow)
    flow.cancel_sign_up!

    @request.query_string = { fb: }.to_query
    get :show, params: { fb: }

    assert_response :gone
    assert_nil response.location
    assert_equal "private, no-store", response.headers["Cache-Control"]
    assert_select 'input[name="otp_code"]', count: 0
    assert_predicate flow.reload, :sign_up_cancelled?
  end

  test "an admitted telephone registration requires Turnstile and consumes an SMS code before birthdate" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    state_key = BaseAppEmailRegistrationSession::SESSION_KEY
    fields = AppSignInPageBindingValue.parameters(session).merge(telephone: "+819012345678", confirm_policy: "1")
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
            fb = assert_registration_phase(auth_app_sign_up_requirements_telephone_otp_path, binding, "contact")
            get :show, params: { fb: }

            assert_response :ok
            assert_select ".cf-turnstile[data-action=signup_telephone_otp]", count: 1
            job = enqueued_jobs.find { |entry| entry.fetch(:job) == Outbound::SmsDeliveryJob }
            options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
            code = OutboundSensitivePayload.decrypt_sms_delivery(options.fetch(:encrypted_payload)).fetch(:otp_code)
            @request.query_string = { fb: }.to_query
            patch :update, params: challenge.merge(otp_code: code)

            assert_response :see_other
            assert_registration_phase(
              auth_app_sign_up_requirements_telephone_birthdate_path, binding,
              "contact_verified",
            )
            assert_equal "telephone_verified", session.fetch(state_key).fetch("phase")
          end
        end
      end
    end
  end

  private

  def assert_registration_phase(path, binding, phase)
    location = URI.parse(response.location)

    assert_equal path, location.path
    fb = URI.decode_www_form(location.query).to_h.fetch("fb")
    flow = binding.association(:sign_up_flows).scope.sole

    assert SignFlowBindingCodec.current?(SignFlowBindingCodec.decode(fb), flow, phase:)
    fb
  end
end
