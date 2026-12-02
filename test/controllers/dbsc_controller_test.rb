# typed: false
# frozen_string_literal: true

require "test_helper"
require_relative "../support/dbsc_registration_challenge_helper"
# require "helpers/global_test_support"

class DbscControllerTest < ActionDispatch::IntegrationTest
  include DbscRegistrationChallengeHelper

  fixtures :client_device_sessions, :client_tokens, :client_token_kinds, :client_token_statuses,
           :client_token_binding_methods, :client_token_dbsc_statuses, :operator_device_sessions,
           :operator_tokens, :operator_token_kinds, :operator_token_statuses,
           :operator_token_binding_methods, :operator_token_dbsc_statuses

  setup do
    @ec_key = OpenSSL::PKey::EC.generate("prime256v1")
    @jwk = JWT::JWK.new(@ec_key, use: "sig", kid: SecureRandom.uuid)
  end

  test "Visa::App: returns unauthorized when no token record exists" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_SESSION_ID => %("fake-session-id") }

    assert_response :unauthorized
  end

  test "Visa::App: registration accepts a proof without aud and binds the root" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    registration = stage_dbsc_registration(token)
    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    # The DBSC Editor's Draft (2026-11-09) requires only `jti`; Chromium 158 with DBSC enabled omits
    # `aud`, which the verifier refused (`missing_audience`) until 2026-12-01.
    proof = JWT.encode(
      { "jti" => registration, "iat" => Time.current.to_i },
      @ec_key, "ES256", { "typ" => "dbsc+jwt", "jwk" => @jwk.export },
    )

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) }

    assert_response :created
    assert_predicate token.reload, :binding_method_dbsc?
    assert_equal response.parsed_body.fetch("session_identifier"), token.dbsc_session_id
    assert_not token.dbsc_challenges.exists?(purpose: "registration")
  end

  test "Visa::App: handles registration with valid proof" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    registration = stage_dbsc_registration(token)

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    proof = generate_dbsc_proof(
      challenge: registration,
      audience: visa_app_dbsc_session_url,
      jwk: @jwk.export,
    )

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) }

    assert_response :created
    response_body = response.parsed_body

    assert_predicate response_body["session_identifier"], :present?
    # Plain HTTP in development: neither the declared attributes nor the cookie carry Secure.
    assert_declared_dbsc_cookie_matches_set_cookie(secure: false)

    token.reload

    assert_equal ClientTokenBindingMethod::DBSC, token.user_token_binding_method_id
    assert_equal ClientTokenDbscStatus::ACTIVE, token.user_token_dbsc_status_id
    assert_equal response_body["session_identifier"], token.dbsc_session_id
    assert_predicate token.dbsc_public_key, :present?
    assert_nil token.dbsc_challenges.find_by(purpose: "registration")
  end

  test "Visa::App: handles registration failure with invalid proof" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    token.dbsc_challenges.create!(purpose: "registration", challenge: SecureRandom.hex(16), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_RESPONSE => "invalid-proof" }

    assert_response :unprocessable_content
    response_body = response.parsed_body

    assert_predicate response_body["error_code"], :present?
  end

  test "Visa::App: handles registration failure without challenge" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    proof = generate_dbsc_proof(
      challenge: dbsc_registration_value(token),
      audience: visa_app_dbsc_session_url,
      jwk: @jwk.export,
    )

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_RESPONSE => DbscHeaderSerializer.string(proof) }

    assert_response :unprocessable_content
    assert_equal "missing_challenge", response.parsed_body["error_code"]
  end

  test "Visa::App: handles refresh challenge when proof is missing" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::DBSC,
      user_token_dbsc_status_id: ClientTokenDbscStatus::ACTIVE,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
      dbsc_session_id: "session-abc",
      dbsc_public_key: @jwk.export,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::SECURE_DBSC_SESSION_ID => %("session-abc") }

    assert_response :forbidden
    assert_predicate response.headers[AuthIoKeys::Headers::DBSC_CHALLENGE], :present?
    assert_predicate response.headers[AuthIoKeys::Headers::SECURE_DBSC_CHALLENGE], :present?

    token.reload

    assert_predicate token.dbsc_challenges.find_by(purpose: "renewal"), :present?
  end

  test "Visa::App: handles refresh verification failure" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::DBSC,
      user_token_dbsc_status_id: ClientTokenDbscStatus::ACTIVE,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
      dbsc_session_id: "session-abc",
      dbsc_public_key: @jwk.export,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    post visa_app_dbsc_session_path,
         headers: {
           AuthIoKeys::Headers::SECURE_DBSC_SESSION_ID => %("session-abc"),
           AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => "invalid-proof",
         }

    assert_response :unprocessable_content
    assert_predicate response.parsed_body["error_code"], :present?
  end

  test "Visa::App: handles successful refresh verification" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::DBSC,
      user_token_dbsc_status_id: ClientTokenDbscStatus::ACTIVE,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
      dbsc_session_id: "session-abc",
      dbsc_public_key: @jwk.export,
    )
    token.dbsc_challenges.create!(purpose: "renewal", challenge: SecureRandom.hex(16), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    # For verification, do NOT include JWK in header (security requirement)
    proof = JWT.encode(
      { "jti" => token.dbsc_challenges.find_by(purpose: "renewal").challenge,
        "aud" => visa_app_dbsc_session_url,
        "iat" => Time.current.to_i, },
      @ec_key,
      "ES256",
      { "typ" => "dbsc+jwt" }, # No jwk header
    )

    post visa_app_dbsc_session_path,
         headers: {
           AuthIoKeys::Headers::SECURE_DBSC_SESSION_ID => %("session-abc"),
           AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof),
         }

    assert_response :no_content
    assert_predicate response.cookies[AuthenticationCookieName.dbsc], :present?

    token.reload

    assert_nil token.dbsc_challenges.find_by(purpose: "renewal")
  end

  test "Visa::App: accepts the unquoted proof and identifier Chromium sends" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    registration = stage_dbsc_registration(token)
    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    proof = generate_dbsc_proof(
      challenge: registration, audience: visa_app_dbsc_session_url,
      jwk: @jwk.export,
    )

    post visa_app_dbsc_session_path, headers: { "Secure-Session-Response" => proof }

    assert_response :created
    session_id = response.parsed_body.fetch("session_identifier")

    assert_equal session_id, token.reload.dbsc_session_id

    renewal = token.dbsc_challenges.create!(
      purpose: "renewal", challenge: SecureRandom.hex(16), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now,
    )
    renewal_proof = JWT.encode(
      { "jti" => renewal.challenge, "aud" => visa_app_dbsc_session_url, "iat" => Time.current.to_i },
      @ec_key, "ES256", { "typ" => "dbsc+jwt" },
    )

    post visa_app_dbsc_session_path,
         headers: { "Sec-Secure-Session-Id" => session_id, "Secure-Session-Response" => renewal_proof }

    assert_response :no_content
    assert_nil token.dbsc_challenges.find_by(purpose: "renewal")
  end

  test "Visa::App: logs the registration refusal code without proof material" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    challenge = stage_dbsc_registration(token)
    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    proof = generate_dbsc_proof(
      challenge: challenge, audience: "https://other.example/dbsc",
      jwk: @jwk.export,
    )
    logged = []

    Rails.logger.stub(:info, ->(message = nil) { logged << message.to_s }) do
      post visa_app_dbsc_session_path, headers: { "Secure-Session-Response" => proof }
    end

    assert_response :unprocessable_content
    assert_equal "audience_mismatch", response.parsed_body.fetch("error_code")
    refusal = logged.find { |line| line.include?("dbsc.registration.refused") }

    assert_includes refusal, "audience_mismatch"
    assert_not_includes refusal, challenge
    assert_not_includes refusal, proof
  end

  test "Visa::App: ends a stale session when the root is unbound" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    token = create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    # Execute with session ID but record not bound to DBSC (no dbsc_session_id)
    # An unregistered session ends in the browser without issuing a challenge.
    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::SECURE_DBSC_SESSION_ID => %("session-abc") }

    assert_response :ok
    assert_equal({ "session_identifier" => "session-abc", "continue" => false }, response.parsed_body)
    assert_not response.cookies.key?(AuthenticationCookieName.dbsc)
  end

  test "Visa::Org: returns unauthorized when no token record exists" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    post visa_org_dbsc_session_path,
         headers: { AuthIoKeys::Headers::SECURE_DBSC_SESSION_ID => %("fake-session-id") }

    assert_response :unauthorized
  end

  test "Visa::Org: handles registration with valid proof" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::NOTHING,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    registration = stage_dbsc_registration(token)

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    proof = generate_dbsc_proof(
      challenge: registration,
      audience: visa_org_dbsc_session_url,
      jwk: @jwk.export,
    )

    post visa_org_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_RESPONSE => DbscHeaderSerializer.string(proof) }

    assert_response :created
    response_body = response.parsed_body

    assert_predicate response_body["session_identifier"], :present?

    token.reload

    assert_equal OperatorTokenBindingMethod::DBSC, token.staff_token_binding_method_id
    assert_equal OperatorTokenDbscStatus::ACTIVE, token.staff_token_dbsc_status_id
    assert_equal response_body["session_identifier"], token.dbsc_session_id
    assert_predicate token.dbsc_public_key, :present?
    assert_nil token.dbsc_challenges.find_by(purpose: "registration")
  end

  test "Visa::Org: handles registration failure with invalid proof" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::NOTHING,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )
    token.dbsc_challenges.create!(purpose: "registration", challenge: SecureRandom.hex(16), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    post visa_org_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_RESPONSE => "invalid-proof" }

    assert_response :unprocessable_content
    response_body = response.parsed_body

    assert_predicate response_body["error_code"], :present?
  end

  test "Visa::Org: handles registration failure without challenge" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::NOTHING,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    proof = generate_dbsc_proof(
      challenge: dbsc_registration_value(token),
      audience: visa_org_dbsc_session_url,
      jwk: @jwk.export,
    )

    post visa_org_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_RESPONSE => DbscHeaderSerializer.string(proof) }

    assert_response :unprocessable_content
    assert_equal "missing_challenge", response.parsed_body["error_code"]
  end

  test "Visa::Org: handles refresh challenge when proof is missing" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::DBSC,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::ACTIVE,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
      dbsc_session_id: "session-abc",
      dbsc_public_key: @jwk.export,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    post visa_org_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_SESSION_ID => %("session-abc") }

    assert_response :forbidden
    assert_predicate response.headers[AuthIoKeys::Headers::DBSC_CHALLENGE], :present?

    token.reload

    assert_predicate token.dbsc_challenges.find_by(purpose: "renewal"), :present?
  end

  test "Visa::Org: handles refresh verification failure" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::DBSC,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::ACTIVE,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
      dbsc_session_id: "session-abc",
      dbsc_public_key: @jwk.export,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    post visa_org_dbsc_session_path,
         headers: {
           AuthIoKeys::Headers::DBSC_SESSION_ID => %("session-abc"),
           AuthIoKeys::Headers::DBSC_RESPONSE => "invalid-proof",
         }

    assert_response :unprocessable_content
    assert_predicate response.parsed_body["error_code"], :present?
  end

  test "Visa::Org: handles successful refresh verification" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::DBSC,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::ACTIVE,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
      dbsc_session_id: "session-abc",
      dbsc_public_key: @jwk.export,
    )
    token.dbsc_challenges.create!(purpose: "renewal", challenge: SecureRandom.hex(16), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    # For verification, do NOT include JWK in header (security requirement)
    proof = JWT.encode(
      { "jti" => token.dbsc_challenges.find_by(purpose: "renewal").challenge,
        "aud" => visa_org_dbsc_session_url,
        "iat" => Time.current.to_i, },
      @ec_key,
      "ES256",
      { "typ" => "dbsc+jwt" }, # No jwk header
    )

    post visa_org_dbsc_session_path,
         headers: {
           AuthIoKeys::Headers::DBSC_SESSION_ID => %("session-abc"),
           AuthIoKeys::Headers::DBSC_RESPONSE => DbscHeaderSerializer.string(proof),
         }

    assert_response :no_content
    assert_predicate response.cookies[AuthenticationCookieName.dbsc], :present?

    token.reload

    assert_nil token.dbsc_challenges.find_by(purpose: "renewal")
  end

  test "Visa::Org: ends a stale session when the root is unbound" do
    host! ENV.fetch("PRIVATE_VISA_STAFF_URL")

    token = create_operator_token(
      authentication_epoch: 0,
      staff_token_kind_id: OperatorTokenKind::BROWSER_WEB,
      staff_token_status_id: OperatorTokenStatus::ACTIVE,
      staff_token_binding_method_id: OperatorTokenBindingMethod::NOTHING,
      staff_token_dbsc_status_id: OperatorTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )

    cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

    # Execute with session ID but record not bound to DBSC (no dbsc_session_id)
    # An unregistered session ends in the browser without issuing a challenge.
    post visa_org_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_SESSION_ID => %("session-abc") }

    assert_response :ok
    assert_equal({ "session_identifier" => "session-abc", "continue" => false }, response.parsed_body)
    assert_not response.cookies.key?(AuthenticationCookieName.dbsc)
  end

  test "Visa::App: token_from_refresh_cookie returns nil when parsing fails" do
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    create_client_token(
      authentication_epoch: 0,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      user_token_status_id: ClientTokenStatus::ACTIVE,
      user_token_binding_method_id: ClientTokenBindingMethod::NOTHING,
      user_token_dbsc_status_id: ClientTokenDbscStatus::NOTHING,
      discard_at: 1.day.from_now,
      purge_eligible_at: 1.day.from_now,
    )

    cookies[AuthenticationCookieName.refresh] = "invalid-token-format"

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::DBSC_RESPONSE => "some-proof" }

    assert_response :unprocessable_content
  end

  test "forgery protection defers to DBSC proof only for same-origin App and Org requests without iat" do
    [
      [Visa::App::Dbsc::SessionsController, :create_client_token,
       "PRIVATE_VISA_SERVICE_URL", :visa_app_dbsc_session_path,],
      [Visa::Org::Dbsc::SessionsController, :create_operator_token,
       "PRIVATE_VISA_STAFF_URL", :visa_org_dbsc_session_path,],
    ].each do |controller, create_token, host_key, route|
      original_forgery_setting = controller.allow_forgery_protection
      controller.allow_forgery_protection = true
      host = ENV.fetch(host_key)
      host!(host)
      https!
      token = send(create_token, authentication_epoch: 0)
      token.update!(authentication_context: "normal") if token.is_a?(OperatorToken)
      cookie = token.rotate_refresh_token!
      cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.refresh}=#{Rack::Utils.escape(cookie)}", URI.parse("https://#{host}/"),
      )
      registration = stage_dbsc_registration(token)
      path = public_send(route)
      origin = "https://#{host}"
      audience = "#{origin}#{path}"
      proof = JWT.encode(
        { "jti" => registration, "aud" => audience },
        @ec_key, "ES256", { "typ" => "dbsc+jwt", "jwk" => @jwk.export },
      )
      headers = { "Origin" => origin, "Secure-Session-Response" => DbscHeaderSerializer.string(proof) }

      [
        headers.merge("Sec-Fetch-Site" => "cross-site"),
        headers.merge("Sec-Fetch-Site" => "same-site"),
        headers.merge("Sec-Fetch-Site" => "same-origin", "Origin" => "https://other.example"),
        headers.merge("Sec-Fetch-Site" => nil),
      ].each do |refused_headers|
        post(path, headers: refused_headers)

        assert_response :unprocessable_content
        assert_not token.reload.binding_method_dbsc?
        assert_not token.dbsc_credential
        assert token.dbsc_challenges.exists?(purpose: "registration")
      end

      same_origin = { "Origin" => origin, "Sec-Fetch-Site" => "same-origin" }
      post(path, headers: same_origin.merge("Secure-Session-Response" => DbscHeaderSerializer.string("invalid")))

      assert_response :unprocessable_content
      assert_not token.reload.binding_method_dbsc?
      assert_not token.dbsc_credential
      assert token.dbsc_challenges.exists?(purpose: "registration")

      post(path, headers: headers.merge(same_origin))

      assert_response :created
      # HTTPS: the cookie is Secure, so the declared attributes must say so too, or Chromium
      # treats every renewal as missing the bound cookie and refreshes again at once.
      assert_declared_dbsc_cookie_matches_set_cookie(secure: true)
      assert_predicate token.reload, :binding_method_dbsc?
      original_digest = token.dbsc_credential.secret_digest
      renewal_headers = same_origin.merge("Sec-Secure-Session-Id" => DbscHeaderSerializer.string(token.dbsc_session_id))

      post(path, headers: renewal_headers.merge("Sec-Fetch-Site" => "cross-site"))

      assert_response :unprocessable_content
      assert_not token.dbsc_challenges.exists?(purpose: "renewal")
      assert_equal original_digest, token.reload.dbsc_credential.secret_digest

      post(path, headers: renewal_headers)

      assert_response :forbidden
      assert_predicate response.headers["Secure-Session-Challenge"], :present?
      assert_not response.cookies.key?(AuthenticationCookieName.dbsc)
      assert_equal original_digest, token.reload.dbsc_credential.secret_digest
      renewal = token.dbsc_challenges.find_by!(purpose: "renewal")
      renewal_proof = JWT.encode(
        { "jti" => renewal.challenge, "aud" => audience },
        @ec_key, "ES256", { "typ" => "dbsc+jwt" },
      )
      post(
        path,
        headers: renewal_headers.merge("Secure-Session-Response" => DbscHeaderSerializer.string(renewal_proof)),
      )

      assert_response :no_content
      assert_not_equal original_digest, token.reload.dbsc_credential.secret_digest
      assert_not token.dbsc_challenges.exists?(purpose: "renewal")
    ensure
      controller.allow_forgery_protection = original_forgery_setting
    end
  end

  test "Visa App and Org retire the old endpoint and enforce the canonical audience" do
    [
      [:create_client_token, "PRIVATE_VISA_SERVICE_URL", "PRIVATE_VISA_STAFF_URL"],
      [:create_operator_token, "PRIVATE_VISA_STAFF_URL", "PRIVATE_VISA_SERVICE_URL"],
    ].each do |create_token, host_key, other_host_key|
      host = ENV.fetch(host_key)
      host!(host)
      https!
      token = send(create_token, authentication_epoch: 0)
      token.update!(authentication_context: "normal") if token.is_a?(OperatorToken)
      refresh = token.rotate_refresh_token!
      cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.refresh}=#{Rack::Utils.escape(refresh)}", URI.parse("https://#{host}/"),
      )
      old_path = "/edge/v0/token/dbsc"
      new_path = "/dbsc/session"
      nonce = stage_dbsc_registration(token)
      origin = "https://#{host}"
      headers = { "Origin" => origin, "Sec-Fetch-Site" => "same-origin" }
      old_proof = generate_dbsc_proof(challenge: nonce, audience: origin + old_path, jwk: @jwk.export)
      old_headers = headers.merge("Secure-Session-Response" => DbscHeaderSerializer.string(old_proof))

      post(old_path, headers: old_headers, as: :json)

      assert_response :not_found
      assert_not token.reload.binding_method_dbsc?
      assert_nil token.dbsc_credential
      assert token.dbsc_challenges.exists?(purpose: "registration")

      post(new_path, headers: old_headers, as: :json)

      assert_response :unprocessable_content
      assert_equal "audience_mismatch", response.parsed_body.fetch("error_code")
      assert_not token.reload.binding_method_dbsc?

      proof = generate_dbsc_proof(challenge: nonce, audience: origin + new_path, jwk: @jwk.export)
      post(new_path, headers: headers.merge("Secure-Session-Response" => DbscHeaderSerializer.string(proof)), as: :json)

      assert_response :created
      assert_equal origin + new_path, response.parsed_body.fetch("refresh_url")
      session_id = token.reload.dbsc_session_id
      headers["Sec-Secure-Session-Id"] = DbscHeaderSerializer.string(session_id)
      credential_digest = token.reload.dbsc_credential.secret_digest
      post(new_path, headers: headers, as: :json)

      assert_response :forbidden
      assert_predicate response.headers["Secure-Session-Challenge"], :present?
      renewal = token.dbsc_challenges.find_by!(purpose: "renewal")
      wrong_audiences = [origin + old_path, "https://#{ENV.fetch(other_host_key)}#{new_path}"]
      wrong_audiences.each do |audience|
        post(new_path, headers: renewal_headers(headers, renewal.challenge, audience), as: :json)

        assert_response :unprocessable_content
        assert_equal "audience_mismatch", response.parsed_body.fetch("error_code")
        assert_equal credential_digest, token.reload.dbsc_credential.secret_digest
        assert token.dbsc_challenges.exists?(purpose: "renewal")
      end

      post(new_path, headers: renewal_headers(headers, renewal.challenge, origin + new_path), as: :json)

      assert_response :no_content
      assert_not_equal credential_digest, token.reload.dbsc_credential.secret_digest
      assert_not token.dbsc_challenges.exists?(purpose: "renewal")
    end
  end

  private

  def assert_declared_dbsc_cookie_matches_set_cookie(secure:)
    declared = response.parsed_body.fetch("credentials").sole.fetch("attributes").split("; ")
    set_cookie =
      Array(response.headers["Set-Cookie"]).flat_map { |value| value.split("\n") }
        .find { |value| value.start_with?("#{AuthenticationCookieName.dbsc}=") }
    actual = set_cookie.split(/;\s*/).drop(1).grep_v(/\Aexpires=/i)

    assert_equal secure, declared.include?("Secure")
    assert_equal declared.map(&:downcase).sort, actual.map(&:downcase).sort
  end

  def renewal_headers(headers, challenge, audience)
    proof = JWT.encode({ "jti" => challenge, "aud" => audience }, @ec_key, "ES256", { "typ" => "dbsc+jwt" })
    headers.merge("Secure-Session-Response" => DbscHeaderSerializer.string(proof))
  end

  def create_client_token(**attributes)
    device_session = client_device_sessions(:one)
    device_session.update!(current_refresh_token_id: nil)
    ClientToken.create!(
      {
        device_session: device_session,
        subject_public_id: device_session.subject_public_id,
      }.merge(attributes),
    )
  end

  def create_operator_token(**attributes)
    device_session = operator_device_sessions(:one)
    device_session.update!(current_refresh_token_id: nil)
    OperatorToken.create!(
      {
        device_session: device_session,
        subject_public_id: device_session.subject_public_id,
      }.merge(attributes),
    )
  end

  def generate_dbsc_proof(challenge:, audience:, jwk:, algorithm: "ES256")
    iat = Time.current.to_i
    payload = {
      "jti" => challenge,
      "aud" => audience,
      "iat" => iat,
    }

    headers = {
      "typ" => "dbsc+jwt",
      "jwk" => jwk,
    }

    JWT.encode(payload, @ec_key, algorithm, headers)
  end
end

# DAMP local route helper aliases for former shared test support.
class DbscControllerTest
  private
end
