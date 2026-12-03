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
    start_ceremony!
    @credential_ref = PublicId.generate
  end

  { immediately_before: -1, at: 0, immediately_after: 1 }.each do |boundary, offset|
    test "App Step-Up email proof #{boundary} ten-minute expiry uses the nearest microsecond" do
      record = ClientStepUpSession.create!(
        user_token: @root, step_up_ceremony_transaction_ref: @ceremony.transaction_id,
        scope: @ceremony.required_scope, method: "email_otp", status: "PENDING", attempt_count: 0,
        return_to: "/verification/email", discard_at: @ceremony.expires_at,
        purge_eligible_at: @ceremony.expires_at + 1.day,
      )
      now = ClientStepUpCeremonyTransaction.database_now
      code = "123456"
      ClientStepUpCeremonyTransaction.stub(:database_now, now) do
        generation = record.issue_bound_email_code!(transaction: @ceremony, credential_ref: @credential_ref, code:)

        assert record.mark_bound_email_delivery!(transaction: @ceremony, generation:, success: true)
      end

      assert_equal now + 10.minutes, record.reload.email_code_expires_at
      decision_time = now + 10.minutes + Rational(offset, 1_000_000)

      ClientStepUpCeremonyTransaction.stub(:database_now, decision_time) do
        assert_equal offset.negative?, BaseStepUpEmail.verify(ceremony: @ceremony, code:)
      end
      assert_equal offset.negative?, record.reload.email_code_consumed_at.present?
    end
  end

  test "App navigation has a separate twenty request budget from five verification attempts" do
    paths = %w(/verification /verification/email /verification/totp)
    operation =
      lambda do |operation:, attributes:|
        assert_includes %w(step_up_email_choices step_up_totp_choices), operation
        assert_equal @root.subject_public_id, attributes.fetch(:sub)
        available_choices("Registered method")
      end
    with_rate_limit_counters do
      with_api(operation) do
        19.times do |index|
          get paths.fetch(index % paths.size)

          assert_response :ok
        end
      end
      4.times do
        post "/verification/totp", params: { otp_code: "" }

        assert_response :bad_request
      end
      post "/verification/passkey/options", headers: { "Accept" => "application/json" }

      assert_response :ok
      post "/verification/email", params: { otp_code: "" }

      assert_response :too_many_requests
      get "/verification"

      assert_response :ok
      get "/verification"

      assert_response :too_many_requests
    end
  end

  test "App email step-up after root refresh rotation verifies a delivered code only once" do
    issued_root = @root
    rotation = ClientToken.rotate_refresh!(presented_refresh_digest: issued_root.refresh_token_digest)

    assert_equal :rotated, rotation.fetch(:status)
    @root = rotation.fetch(:token)
    start_ceremony!
    bind_existing_grant!(issued_root:)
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
      assert_includes response.body, I18n.t("sign.step_up_email.invalid_code")
      assert_includes response.body, 'name="otp_code"'
      session[:pre_step_up_authentication_state] = "pre-step-up"
      post "/verification/email", params: { otp_code: code }

      assert_response :see_other
      assert_equal "/verification/completion", URI(response.location).path
      assert_nil session[:pre_step_up_authentication_state]

      assert_auth_sid_expired
      assert_equal "email_otp", @ceremony.reload.method
      record = ClientStepUpSession.find_by!(step_up_ceremony_transaction_ref: @ceremony.transaction_id)

      assert_predicate record.email_code_consumed_at, :present?
      assert_equal 1, record.attempt_count
      post "/verification/email", params: { otp_code: code }

      assert_response :bad_request
    end
  end

  # The window compares against database time while the request runs, so an exact 30-second
  # boundary cannot be pinned; 29 and 31 seconds bracket it.
  test "App email step-up resend is refused inside thirty seconds and replaces the code after it" do
    bind_existing_grant!(issued_root: @root)
    codes = []
    operation =
      lambda do |operation:, attributes:|
        assert_equal "step_up_email_deliver", operation
        codes << attributes.fetch(:otp_code)
        proof("delivered")
      end
    with_rate_limit_counters do
      with_api(operation) do
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :ok
        assert_includes response.body, I18n.t("sign.step_up_email.resend")
        assert_includes response.body, @credential_ref
        record = ClientStepUpSession.find_by!(step_up_ceremony_transaction_ref: @ceremony.transaction_id)

        issue_code_seconds_ago!(record, 29)
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :too_many_requests
        assert_includes response.body, I18n.t("sign.step_up_email.resend_wait")
        assert_includes response.body, 'name="otp_code"'
        assert_equal 1, codes.size

        travel 61.seconds
        issue_code_seconds_ago!(record, 31)
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :ok
        assert_equal 2, codes.size

        wrong = (codes.last == "000000") ? "000001" : "000000"
        travel 61.seconds
        post "/verification/email", params: { otp_code: wrong, contact_ref: @credential_ref }

        assert_response :unprocessable_content
        assert_equal 1, record.reload.attempt_count

        2.upto(ContactOtpTimingValue::RESEND_LIMIT) do |resend_number|
          travel 61.seconds
          issue_code_seconds_ago!(record, 31)
          post "/verification/email/delivery", params: { contact_ref: @credential_ref }

          assert_response :ok
          assert_equal resend_number, @ceremony.reload.otp_resend_count
          assert_equal 1, record.reload.attempt_count
        end

        travel 61.seconds
        issue_code_seconds_ago!(record, 31)
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :unprocessable_content
        assert_includes response.body, I18n.t("otp.resend.limit_reached")
        assert_includes response.body, I18n.t("otp.resend.start_new_ceremony")
        assert_select 'form[action="/verification/cancellation"]'
        assert_equal ContactOtpTimingValue::RESEND_LIMIT, @ceremony.reload.otp_resend_count
        assert_equal ContactOtpTimingValue::RESEND_LIMIT + 1, codes.size

        travel 61.seconds
        post "/verification/email", params: { otp_code: codes.last, contact_ref: @credential_ref }

        assert_response :see_other
        assert_equal "/verification/completion", URI(response.location).path
        assert_equal 1, record.reload.attempt_count
      end
    end
  end

  test "App Step-Up cancellation and restart preserve cooldown and the five-failure budget" do
    with_rate_limit_counters do
      bind_existing_grant!(issued_root: @root)
      codes = []
      operation =
        lambda do |operation:, attributes:|
          assert_equal "step_up_email_deliver", operation
          codes << attributes.fetch(:otp_code)
          proof("delivered")
        end

      with_api(operation) do
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :ok
        record = ClientStepUpSession.find_by!(step_up_ceremony_transaction_ref: @ceremony.transaction_id)
        wrong = (codes.last == "000000") ? "000001" : "000000"
        post "/verification/email", params: { otp_code: wrong, contact_ref: @credential_ref }

        assert_response :unprocessable_content
        assert_equal 1, record.reload.attempt_count

        post "/verification/cancellation"

        assert_response :see_other
        assert_equal "canceled", @ceremony.reload.status
        start_ceremony!
        bind_existing_grant!(issued_root: @root)
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :too_many_requests
        assert_includes response.body, I18n.t("sign.step_up_email.resend_wait")
        assert_equal 1, record.reload.attempt_count

        issue_code_seconds_ago!(record, 31)
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :ok
        assert_equal 1, record.reload.attempt_count
        assert_equal 0, @ceremony.reload.otp_resend_count

        travel 61.seconds
        4.times do
          wrong = (codes.last == "000000") ? "000001" : "000000"
          post "/verification/email", params: { otp_code: wrong, contact_ref: @credential_ref }

          assert_response :unprocessable_content
        end
        assert_equal ContactOtpTimingValue::FAILURE_LIMIT, record.reload.attempt_count

        post "/verification/cancellation"

        assert_response :see_other
        start_ceremony!
        bind_existing_grant!(issued_root: @root)
        post "/verification/email/delivery", params: { contact_ref: @credential_ref }

        assert_response :conflict
        assert_equal ContactOtpTimingValue::FAILURE_LIMIT, record.reload.attempt_count
        assert_equal 2, codes.size
      end
    end
  end

  test "App email step-up wrong code keeps the resend button for the chosen address" do
    bind_existing_grant!(issued_root: @root)
    code = nil
    operation =
      lambda do |operation:, attributes:|
        code = attributes.fetch(:otp_code)
        proof("delivered")
      end
    with_api(operation) do
      post "/verification/email/delivery", params: { contact_ref: @credential_ref }
      wrong = (code == "000000") ? "000001" : "000000"
      post "/verification/email", params: { otp_code: wrong, contact_ref: @credential_ref }

      assert_response :unprocessable_content
      assert_includes response.body, I18n.t("sign.step_up_email.resend")

      post "/verification/email", params: { otp_code: wrong, contact_ref: "malformed" }

      assert_response :unprocessable_content
      assert_not_includes response.body, I18n.t("sign.step_up_email.resend")
    end
  end

  test "App email step-up returns 503 and records failed delivery when Governance is unavailable" do
    bind_existing_grant!(issued_root: @root)
    operation =
      lambda do |operation:, attributes:|
        assert_equal "step_up_email_deliver", operation
        assert_equal @credential_ref, attributes.fetch(:contact_ref)
        ClientAuthApiClient::Result.new(status: :unavailable, reason: "http_status", claims: nil)
      end
    with_api(operation) do
      post "/verification/email/delivery", params: { contact_ref: @credential_ref }
    end

    assert_response :service_unavailable
    record = ClientStepUpSession.find_by!(step_up_ceremony_transaction_ref: @ceremony.transaction_id)

    assert_equal "failed", record.email_delivery_state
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

      assert_auth_sid_expired
      assert_equal "totp", @ceremony.reload.method
    end
  end

  test "App TOTP step-up re-renders the form with an alert when the proof is rejected" do
    operations = []
    operation =
      lambda do |operation:, attributes:|
        operations << operation
        case operation
        when "step_up_totp_choices" then available_choices("Authenticator")
        when "step_up_totp_verify"
          proof("invalid", "sub" => @root.subject_public_id, "credential_ref" => @credential_ref)

        else flunk("unexpected TOTP proof operation")
        end
      end
    with_api(operation) do
      post "/verification/totp", params: { credential_ref: @credential_ref, otp_code: "654321" }
    end

    assert_response :unprocessable_content
    assert_equal %w(step_up_totp_verify step_up_totp_choices), operations
    assert_select "p[role='alert']", text: I18n.t("sign.step_up_totp.invalid_code")
    assert_select "form[action='/verification/totp'] input[name='otp_code']", count: 1
    assert_nil @ceremony.reload.method
  end

  test "App TOTP step-up re-renders the form without calling verify for a non six digit code" do
    operations = []
    operation =
      lambda do |operation:, **|
        operations << operation
        available_choices("Authenticator")
      end
    with_api(operation) do
      %w(12345 1234567 abcdef).each do |otp_code|
        post "/verification/totp", params: { credential_ref: @credential_ref, otp_code: }

        assert_response :unprocessable_content
        assert_select "p[role='alert']", text: I18n.t("sign.step_up_totp.invalid_code")
      end
    end

    assert_equal %w(step_up_totp_choices) * 3, operations
  end

  test "App TOTP step-up form has no alert on first display" do
    with_api(->(**) { available_choices("Authenticator") }) do
      get "/verification/totp"
    end

    assert_response :ok
    assert_select "p[role='alert']", count: 0
  end

  private

  def assert_auth_sid_expired
    name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    deletion = Array(response.headers["Set-Cookie"]).find { |header| header.start_with?("#{name}=;") }

    assert_predicate cookies[name], :blank?
    assert_predicate deletion, :present?
    assert_match(/; max-age=0(?:;|\z)/i, deletion)
  end

  def start_ceremony!
    @ceremony = ClientStepUpCeremonyTransaction.create_transaction!(
      actor_ref: @root.subject_public_id, session_ref: @root.public_id, required_scope: "oidc_authorization",
      allowed_methods: %w(passkey email_otp totp),
    )
    admit_browser!
  end

  def admit_browser!
    _, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: @ceremony.transaction_id,
    )
    name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    cookies[name] = sid
  end

  def bind_existing_grant!(issued_root:)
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
    grant =
      OpAppGrant.find_or_create_by!(client_token_id: issued_root.id, oidc_client_id: client.client_id) do |record|
        record.authentication_epoch = 0
        record.dpop_jkt = SecureRandom.urlsafe_base64(32)
      end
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

  def issue_code_seconds_ago!(record, seconds)
    record.reload
    lifetime = record.email_code_expires_at - record.email_code_issued_at
    issued_at = ClientStepUpSession.database_now - seconds.seconds
    record.update!(email_code_issued_at: issued_at, email_code_expires_at: issued_at + lifetime)
  end
end
