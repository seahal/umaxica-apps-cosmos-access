# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseAppEmailSignInsControllerTest < ActionController::TestCase
  include ActiveJob::TestHelper

  self.fixture_table_names = []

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
                  assert_email_phase_redirect(binding)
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
              fb = assert_email_phase_redirect(binding)
              job = enqueued_jobs.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
              options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
              code = OutboundSensitivePayload.decrypt_email_otp(options.fetch(:params).fetch(:encrypted_hotp_token))
              @request.query_string = { fb: }.to_query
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
  test "only a signed stale write for the browser owned flow halts it" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    locator_key = AuthAppSignFlowBinding::LOCATOR_KEY
    nonce = SecureRandom.urlsafe_base64(32)
    flow = binding.sign_in_flows.create!(
      entry_method: "email", step: "email_otp", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    stale = SignFlowBindingCodec.encode(flow)
    flow.renew_auth_phase!("email_otp")
    current = SignFlowBindingCodec.encode(flow.reload)

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        session[locator_key] = nonce
        [nil, stale, "invalid", current].each do |fb|
          session[locator_key] = "foreign" if fb == current
          get :edit, params: { fb: }.compact.merge(AppSignInPageBindingValue.parameters(session))

          assert_response :gone
          assert_predicate flow.reload, :sign_in_primary_pending?
        end

        session[locator_key] = nonce
        @request.query_string = { fb: stale }.to_query
        patch :update, params: { otp_code: "123456" }

        assert_response :gone
        assert_predicate flow.reload, :sign_in_halted?
        assert_nil session[locator_key]
      end
    end
  end

  test "a correctly signed expired Flow is refused without changing its state" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    binding, _ceremony, _parent, sid = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = sid
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    now = ClientSignInFlow.database_now
    flow = binding.sign_in_flows.create!(
      entry_method: "email", step: "email_otp", nonce_digest: Digest::SHA256.hexdigest(nonce),
      issued_at: now - 2.minutes, expires_at: now - 1.minute,
    )
    fb = SignFlowBindingCodec.encode(flow)

    get :edit, params: { fb: }

    assert_response :gone
    assert_predicate flow.reload, :sign_in_primary_pending?
    assert_equal nonce, session[AuthAppSignFlowBinding::LOCATOR_KEY]
  end

  test "email method cancellation ends the Flow, OTP and OIDC parent" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    Flipper.enable(:sign_in_available_app)
    binding, ceremony, parent, sid = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    @request.cookies[cookie_name] = sid
    result = ClientAuthApiClient::Result.new(status: :verified, claims: { "result" => "not_active" }, reason: nil)
    api = Minitest::Mock.new
    email = "cancel-#{SecureRandom.hex(8)}@example.test"
    api.expect(:call, result, operation: "email_authentication_lookup", attributes: { email: })

    ClientAuthApiClient.stub(:new, -> { api }) do
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        post :create, params: AppSignInPageBindingValue.parameters(session).merge(
          "email" => email, "cf-turnstile-response" => "fixture-challenge",
        )
      end
    end

    assert_response :see_other
    fb = assert_email_phase_redirect(binding)
    flow = binding.association(:sign_in_flows).scope.sole
    ref = session.fetch(Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY).fetch("otp_ref")
    @request.query_string = { fb: }.to_query
    delete :destroy

    assert_response :see_other
    assert_equal "/oidc/cancellation", URI.parse(response.location).path
    assert_predicate flow.reload, :sign_in_cancelled?
    assert_predicate ceremony.reload, :cancelled?
    assert_predicate parent.reload, :canceled?
    assert ClientEmailCeremonyTransaction.find_by!(transaction_id: ref).otp_cancelled_at
    assert_nil session[AuthAppSignFlowBinding::LOCATOR_KEY]

    get :edit, params: { fb: }

    assert_response :gone
    api.verify
  end

  private

  def assert_email_phase_redirect(binding)
    location = URI.parse(response.location)

    assert_equal edit_auth_app_sign_in_email_path, location.path
    fb = URI.decode_www_form(location.query).to_h.fetch("fb")
    flow = binding.association(:sign_in_flows).scope.sole

    assert SignFlowBindingCodec.current?(SignFlowBindingCodec.decode(fb), flow, phase: "email_otp")
    fb
  end
end
