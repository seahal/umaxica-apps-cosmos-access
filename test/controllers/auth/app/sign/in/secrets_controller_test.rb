# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::SecretsControllerTest < ActionController::TestCase
  self.fixture_table_names = []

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
    @request.env["HTTP_SEC_FETCH_MODE"] = "navigate"
    @request.env["HTTP_SEC_FETCH_DEST"] = "document"
    Flipper.enable(:sign_in_available_app)
    bind_admission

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
    binding, ceremony, transaction = bind_admission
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

    ClientAuthApiClient.stub(:new, -> { client }) do
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        post :create, params: input

        assert_response :unprocessable_content
        assert_select "[role='alert']", text: I18n.t("sign.app.authentication.secret.create.invalid"), count: 1
        assert_empty client.requests
        assert_select "input[name='identifier_type'][value='email'][checked]"
        assert_select "input[name='email'][value=?]", input.fetch(:email)

        client.result = ClientAuthApiClient::Result.new(
          status: :verified, reason: nil, claims: { "result" => "not_active" },
        )
        challenge = { "cf-turnstile-response" => "fixture-challenge" }
        post :create, params: input.merge(challenge)

        assert_response :unprocessable_content
        assert_select "[role='alert']", text: I18n.t("sign.app.authentication.secret.create.invalid")
        flow = ClientSignInFlow.find_sole_by(auth_admission_binding_id: binding.id)

        assert_predicate flow, :sign_in_primary_pending?
        assert_not_predicate ceremony.reload, :authentication_evidence_recorded?

        client.result = result
        post :create, params: input.merge(challenge)

        assert_redirected_to auth_app_sign_oidc_handoff_path
        assert_response :see_other
        assert_equal "secret", ceremony.reload.authentication_method
        assert_equal subject, ceremony.authentication_subject_ref
        assert_predicate ClientSignInFlow.find_sole_by(auth_admission_binding_id: binding.id), :sign_in_completed?
        assert_equal 2, client.requests.size
        operation, attributes = client.requests.first

        assert_equal "secret_authentication", operation
        assert_equal input.fetch(:email), attributes.fetch(:identifier)
        assert_equal transaction_ref, attributes.fetch(:authorization_ref)
        assert_equal ceremony.id, attributes.fetch(:ceremony_id)
        assert_equal attributes.fetch(:secret), input.fetch(:secret)
      end
    end
  end

  test "an unsupported Secret outcome halts the claimed flow without recording evidence" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, ceremony, = bind_admission
    Flipper.enable(:sign_in_available_app)
    result = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil, claims: { "result" => "refused" },
    )
    client = ProofClient.new(result, [])
    input = AppSignInPageBindingValue.parameters(session).merge(
      :identifier_type => "email", :email => "fixture@example.test", :secret => SecureRandom.base58(32),
      "cf-turnstile-response" => "fixture-challenge",
    )

    ClientAuthApiClient.stub(:new, -> { client }) do
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        post :create, params: input
      end
    end

    assert_response :gone
    assert_equal 1, client.requests.size
    assert_predicate ClientSignInFlow.find_sole_by(auth_admission_binding_id: binding.id), :sign_in_halted?
    assert_not_predicate ceremony.reload, :authentication_evidence_recorded?
  end

  test "an unreachable rate-limit counter refuses the Secret with 503 before verification" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    _binding, ceremony, = bind_admission
    Flipper.enable(:sign_in_available_app)
    client = ProofClient.new(nil, [])
    input = AppSignInPageBindingValue.parameters(session).merge(
      "identifier_type" => "email", "email" => "fixture@example.test", "secret" => SecureRandom.base58(32),
      "cf-turnstile-response" => "fixture-challenge",
    )

    ClientAuthApiClient.stub(:new, -> { client }) do
      TurnstileVerifierStub.stub(:verify_for_ceremony, { "success" => true }) do
        Rails.configuration.x.rate_limit.fetch(:store).with(UnreachableCounter.new) do
          post :create, params: input
        end
      end
    end

    assert_response :service_unavailable
    assert_empty client.requests
    assert_nil ceremony.reload.authentication_method
  end

  private

  def bind_admission
    binding, ceremony, transaction, raw_sid = AuthAdmissionTestFactory.admit!
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    [binding, ceremony, transaction]
  end
end
