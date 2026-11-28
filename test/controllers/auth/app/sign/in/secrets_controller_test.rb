# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::SecretsControllerTest < ActionController::TestCase
  # Stands in for an unreachable Valkey: RedisCacheStore swallows the error and answers nil.
  class UnreachableCounter
    def increment(*, **) = nil
  end

  ProofClient =
    Struct.new(:result, :requests) do
      def call(operation:, attributes:)
        requests << [operation, attributes]
        result
      end
    end

  test "the historical Secret form renders one Turnstile under a live admission" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    session[BaseFapiAuthAdmission::SESSION_KEY] = SecureRandom.urlsafe_base64(32)
    @request.env["HTTP_SEC_FETCH_MODE"] = "navigate"
    @request.env["HTTP_SEC_FETCH_DEST"] = "document"
    Flipper.enable(:sign_in_available_app)
    ceremony, = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate,
    )
    binding = Struct.new(:authorization_transaction, :entry_intent).new(Struct.new(:oidc_prompt).new(nil), "sign_in")

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          get :new, params: AppSignInPageBindingValue.parameters(session)

          assert_response :ok
          assert_equal "/sign/in/secret/new", new_auth_app_sign_in_secret_path
          assert_equal "/sign/in/secret", auth_app_sign_in_secret_path
          assert_select "form[action=?][method='post']",
                        auth_app_sign_in_secret_path(AppSignInPageBindingValue.parameters(session)), count: 1 do
            assert_select "input[name='email'][type='email']:not([required])", count: 1
            assert_select "input[name='secret'][type='password']", count: 1
            assert_select ".cf-turnstile", count: 1
          end
          assert_includes response.headers.fetch("Cache-Control"), "no-store"
        end
      end
    end
  end

  test "the Secret form returns unavailable while App sign-in is stopped" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    session[BaseFapiAuthAdmission::SESSION_KEY] = SecureRandom.urlsafe_base64(32)
    Flipper.disable(:sign_in_available_app)

    get :new

    assert_response :service_unavailable
    assert_select "form[action='/sign/in/secret']", count: 0
  end

  test "a live admission and verified Secret continue to the OIDC handoff" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, transaction = AuthAdmissionTestFactory.admit!
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    Flipper.enable(:sign_in_available_app)
    transaction_ref = transaction.transaction_id
    subject = PublicId.generate
    result = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil, claims: { "result" => "verified", "sub" => subject, "authentication_epoch" => 0 },
    )
    client = ProofClient.new(result, [])
    input = AppSignInPageBindingValue.parameters(session).merge(
      identifier_type: "email", email: "fixture@example.test", telephone: "09012345678",
      secret: SecureRandom.base58(32),
    )

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          ClientAuthApiClient.stub(:new, -> { client }) do
            TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
              post :create, params: input

              assert_response :unprocessable_content
              assert_select "[role='alert']", text: I18n.t("sign.app.authentication.secret.create.invalid"), count: 1
              assert_empty client.requests
              assert_select "input[name='identifier_type'][value='email'][checked]"
              assert_select "input[name='email'][value=?]", input.fetch(:email)

              post :create, params: input.merge("cf-turnstile-response" => "fixture-challenge")

              assert_redirected_to auth_app_sign_oidc_handoff_path
              assert_response :see_other
              assert_equal "secret", ceremony.reload.authentication_method
              assert_equal subject, ceremony.authentication_subject_ref
              assert_equal 1, client.requests.size
              operation, attributes = client.requests.first

              assert_equal "secret_authentication", operation
              assert_equal input.fetch(:email), attributes.fetch(:identifier)
              assert_equal transaction_ref, attributes.fetch(:authorization_ref)
              assert_equal ceremony.id, attributes.fetch(:ceremony_id)
              assert_equal attributes.fetch(:secret), input.fetch(:secret)
            end
          end
        end
      end
    end
  end

  test "an unreachable rate-limit counter refuses the Secret with 503 before verification" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, = AuthAdmissionTestFactory.admit!
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    Flipper.enable(:sign_in_available_app)
    client = ProofClient.new(nil, [])
    input = AppSignInPageBindingValue.parameters(session).merge(
      "identifier_type" => "email", "email" => "fixture@example.test", "secret" => SecureRandom.base58(32),
      "cf-turnstile-response" => "fixture-challenge",
    )

    @controller.stub(:registration_auth_session, ceremony) do
      BaseAuthAdmissionCoordinator.stub(:find_admission_binding!, binding) do
        BaseAuthAdmissionCoordinator.stub(:validate_switch_request!, nil) do
          ClientAuthApiClient.stub(:new, -> { client }) do
            TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
              Rails.configuration.x.rate_limit.fetch(:store).with(UnreachableCounter.new) do
                post :create, params: input
              end
            end
          end
        end
      end
    end

    assert_response :service_unavailable
    assert_empty client.requests
    assert_nil ceremony.reload.authentication_method
  end
end
