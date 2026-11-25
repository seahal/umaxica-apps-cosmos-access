# frozen_string_literal: true

require "test_helper"

class AuthStepUpCodesTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    now = ClientToken.database_now
    @root = ClientToken.create!(
      subject_public_id: PublicId.generate, authentication_epoch: 0,
      authentication_event_at: now, established_authentication_method: "passkey",
      root_login_established_at: now,
    )
    @root.rotate_refresh_token!
    @ceremony = ClientStepUpCeremonyTransaction.create_transaction!(
      actor_ref: @root.subject_public_id, session_ref: @root.public_id, required_scope: "oidc_authorization",
      allowed_methods: %w(passkey email_otp totp),
    )
    admit_browser!
    @credential_ref = PublicId.generate
  end

  test "App email step-up verifies a delivered code only once" do
    bind_existing_grant!
    code = nil
    operation =
      lambda do |operation:, attributes:|
        case operation
        when "step_up_email_choices"
          available_choices("r•••@example.test")
        when "step_up_email_deliver"
          assert_equal @root.subject_public_id, attributes.fetch(:sub)
          assert_equal @credential_ref, attributes.fetch(:contact_ref)
          assert_equal @ceremony.transaction_id, attributes.fetch(:transaction_ref)
          code = attributes.fetch(:otp_code)
          proof("delivered")
        else
          flunk("unexpected email proof operation")
        end
      end
    with_api(operation) do
      get "/verification/email"

      assert_response :ok
      assert_includes response.body, "r•••@example.test"
      post "/verification/email/delivery", params: { contact_ref: @credential_ref }

      assert_response :ok
      assert_match(/\A[0-9]{6}\z/, code)
      wrong = (code == "000000") ? "000001" : "000000"
      post "/verification/email", params: { otp_code: wrong }

      assert_response :unprocessable_content
      session[:pre_step_up_authentication_state] = "pre-step-up"
      post "/verification/email", params: { otp_code: code }

      assert_response :see_other
      assert_equal "/verification/completion", URI(response.location).path
      assert_nil session[:pre_step_up_authentication_state]

      auth_sid_cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"

      assert_nil cookies[auth_sid_cookie_name]
      assert_equal "email_otp", @ceremony.reload.method
      record = ClientStepUpSession.find_by!(step_up_ceremony_transaction_ref: @ceremony.transaction_id)

      assert_predicate record.email_code_consumed_at, :present?
      assert_equal 1, record.attempt_count
      post "/verification/email", params: { otp_code: code }

      assert_response :bad_request
    end
  end

  test "App TOTP step-up accepts the proof for the selected credential and subject" do
    operation =
      lambda do |operation:, attributes:|
        case operation
        when "step_up_totp_choices"
          available_choices("Authenticator")
        when "step_up_totp_verify"
          assert_equal(
            { sub: @root.subject_public_id, credential_ref: @credential_ref, otp_code: "123456" },
            attributes,
          )
          proof(
            "verified", "sub" => @root.subject_public_id, "credential_ref" => @credential_ref,
                        "authentication_epoch" => 0,
          )
        else
          flunk("unexpected TOTP proof operation")
        end
      end
    with_api(operation) do
      get "/verification/totp"

      assert_response :ok
      assert_includes response.body, @credential_ref
      session[:pre_step_up_authentication_state] = "pre-step-up"
      post "/verification/totp", params: { credential_ref: @credential_ref, otp_code: "123456" }

      assert_response :see_other
      assert_equal "/verification/completion", URI(response.location).path
      assert_nil session[:pre_step_up_authentication_state]

      auth_sid_cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"

      assert_nil cookies[auth_sid_cookie_name]
      assert_equal "totp", @ceremony.reload.method
    end
  end

  private

  def admit_browser!
    _, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: @ceremony.transaction_id,
    )
    name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    cookies[name] = sid
  end

  def bind_existing_grant!
    client = OidcClientRegistry.find!("base-app-ww")
    callback = client.redirect_uris.find { |uri| URI.parse(uri).path == "/verification/oidc/callback" }
    authorization = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent: "step_up", params: {
        client_id: client.client_id,
        redirect_uri: callback,
        response_type: "code",
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: SecureRandom.urlsafe_base64(32),
        code_challenge_method: "S256",
        prompt: "login",
      },
    ).transaction
    grant = OpAppGrant.create!(
      client_token_id: @root.id, oidc_client_id: client.client_id, authentication_epoch: 0,
      dpop_jkt: SecureRandom.urlsafe_base64(32),
    )
    ClientOidcStepUpBinding.create!(
      authorization_transaction: authorization, step_up_ceremony_transaction: @ceremony,
      grant:,
    )
  end

  def available_choices(label)
    proof("available", "sub" => @root.subject_public_id, "choices" => [[@credential_ref, label]])
  end

  def proof(result, attributes = {})
    ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: attributes.merge("result" => result))
  end

  def with_api(operation, &)
    api = Struct.new(:operation) do
      def call(**args) = operation.call(**args)
    end.new(operation)
    ClientAuthApiClient.stub(:new, ->(**) { api }, &)
  end
end
