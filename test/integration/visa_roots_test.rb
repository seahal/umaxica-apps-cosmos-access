# frozen_string_literal: true

require "test_helper"

class VisaRootsTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  test "Visa APP and ORG DBSC registration refuse a missing session without creating tokens" do
    [ENV.fetch("PUBLIC_VISA_SERVICE_URL"), ENV.fetch("PUBLIC_VISA_STAFF_URL")].each do |host|
      browser = open_session
      browser.host!(host)
      browser.https!
      assert_no_difference ["ClientToken.count", "OperatorToken.count"] do
        browser.post("/dbsc/session", params: {}, as: :json)
      end

      assert_equal 422, browser.response.status
      assert_equal "record_missing", browser.response.parsed_body.fetch("error_code")
      assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
    end
  end

  test "authenticated Visa APP and ORG checks advertise realm-local DBSC registration" do
    [
      {
        host: ENV.fetch("PUBLIC_VISA_SERVICE_URL"),
        resource_type: "client",
        owner_attribute: :subject_public_id,
        token_class: ClientToken,
        device_class: ClientDeviceSession,
      },
      {
        host: ENV.fetch("PUBLIC_VISA_STAFF_URL"),
        resource_type: "operator",
        owner_attribute: :subject_public_id,
        token_class: OperatorToken,
        device_class: OperatorDeviceSession,
      },
    ].each do |configuration|
      owner_attribute = configuration.fetch(:owner_attribute)
      device = configuration.fetch(:device_class).create!(
        subject_public_id: "device-owner",
      )
      token = configuration.fetch(:token_class).create!(
        owner_attribute => "device-owner", :authentication_epoch => 0, :device_session => device,
      )
      token.update!(authentication_context: "normal") if configuration.fetch(:resource_type) == "operator"
      token.rotate_refresh_token!
      token.dbsc_challenges.create!(purpose: "registration", challenge: SecureRandom.urlsafe_base64(32), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)
      host = configuration.fetch(:host)
      type = configuration.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: device.subject_public_id, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: device.public_id, oidc_jti: token.oidc_jti,
        authentication_context: AuthenticationContextValue::NORMAL_KEY,
      )
      access_token = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser = open_session
      browser.host!(host)
      browser.https!
      browser.cookies[AuthenticationCookieName.access] = access_token

      browser.get("/edge/v0/token/check", headers: { "Accept" => "application/json" })

      assert_equal 200, browser.response.status, host
      assert browser.response.parsed_body.fetch("authenticated")

      registration = browser.response.headers[AuthIoKeys::Headers::SECURE_DBSC_REGISTRATION]

      assert_predicate registration, :present?, host
      assert_equal registration, browser.response.headers[AuthIoKeys::Headers::DBSC_REGISTRATION], host
      assert_includes registration, "(ES256 RS256);", host
      assert_includes registration, 'path="/dbsc/session"', host
      assert_includes registration, "challenge=", host
      assert_predicate token.reload.dbsc_challenges.find_by(purpose: "registration").challenge, :present?, host
    end
  end

  %w(registration renewal).each do |purpose|
    test "Visa DBSC #{purpose} without iat enforces challenge expiry for App and Org" do
      now = Time.current.change(usec: 0)
      travel_to(now) do
        [
          [ClientToken, ClientDeviceSession, "PUBLIC_VISA_SERVICE_URL"],
          [OperatorToken, OperatorDeviceSession, "PUBLIC_VISA_STAFF_URL"],
        ].each do |token_class, device_class, host_key|
          [-1, 0, 1].each do |offset|
            device = device_class.create!(subject_public_id: PublicId.generate)
            token = token_class.create!(
              authentication_epoch: 0, subject_public_id: device.subject_public_id, device_session: device,
            )
            key = OpenSSL::PKey::EC.generate("prime256v1")
            jwk = JWT::JWK.new(key).export
            jwt_headers = { "typ" => "dbsc+jwt" }
            headers = {}
            if purpose == "registration"
              jwt_headers["jwk"] = jwk
            else
              session_id = SecureRandom.uuid
              binding_attribute = DbscRecordAdapter.binding_method_attribute(token)
              token.update!(
                binding_attribute => DbscRecordAdapter.binding_method_class(token)::DBSC,
                DbscRecordAdapter.dbsc_status_attribute(token) => DbscRecordAdapter.dbsc_status_class(token)::ACTIVE,
                :dbsc_session_id => session_id, :dbsc_public_key => jwk,
              )
              headers["Sec-Secure-Session-Id"] = DbscHeaderSerializer.string(session_id)
            end
            nonce = token.dbsc_challenges.create!(
              purpose: purpose, challenge: SecureRandom.hex(16),
              expires_at: now + Rational(offset, 1_000_000),
            )
            browser = open_session
            host = ENV.fetch(host_key)
            browser.host!(host)
            browser.https!
            browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
            proof = JWT.encode(
              { "jti" => nonce.challenge, "aud" => "https://#{host}/dbsc/session" },
              key, "ES256", jwt_headers,
            )
            headers["Secure-Session-Response"] = DbscHeaderSerializer.string(proof)
            browser.post("/dbsc/session", as: :json, headers: headers)

            success_status = (purpose == "registration") ? 201 : 204

            assert_equal(
              offset.positive? ? success_status : 422, browser.response.status,
              "#{host_key} offset #{offset}",
            )
            assert_equal offset.positive?, browser.response.cookies.key?(AuthenticationCookieName.dbsc)
            assert_equal !offset.positive?, token.dbsc_challenges.exists?(purpose: purpose)
            assert_equal "challenge_expired", browser.response.parsed_body.fetch("error_code") unless offset.positive?
          end
        end
      end
    end
  end

  test "Visa APP DBSC registration accepts a session-bound proof and rejects a wrong audience" do
    device = ClientDeviceSession.create!(subject_public_id: "client-dbsc")
    token = ClientToken.create!(
      authentication_epoch: 0, subject_public_id: device.subject_public_id,
      device_session: device,
    )
    token.dbsc_challenges.create!(
      purpose: "registration", challenge: SecureRandom.hex(16),
      expires_at: ClientToken.database_now + DbscProofVerifier::CHALLENGE_TTL,
    )
    browser = open_session
    host = ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    browser.host!(host)
    browser.https!
    browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    key = OpenSSL::PKey::EC.generate("prime256v1")
    jwk = JWT::JWK.new(key, use: "sig", kid: SecureRandom.uuid)
    wrong_host = ENV.fetch("PUBLIC_VISA_STAFF_URL")
    payload = { "jti" => token.reload.dbsc_challenges.find_by(purpose: "registration").challenge,
                "aud" => "https://#{wrong_host}/dbsc/session",
                "iat" => Time.current.to_i, }
    proof = JWT.encode(payload, key, "ES256", { "typ" => "dbsc+jwt", "jwk" => jwk.export })
    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) },
    )

    assert_equal 422, browser.response.status
    assert_equal "audience_mismatch", browser.response.parsed_body.fetch("error_code")
    assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
    assert_predicate token.reload.dbsc_challenges.find_by(purpose: "registration").challenge, :present?

    payload["aud"] = "https://#{host}/dbsc/session"
    wrong_key = OpenSSL::PKey::EC.generate("prime256v1")
    forged = JWT.encode(payload, wrong_key, "ES256", { "typ" => "dbsc+jwt", "jwk" => jwk.export })
    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(forged) },
    )

    assert_equal 422, browser.response.status
    assert_equal "invalid_proof", browser.response.parsed_body.fetch("error_code")
    assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
    assert_predicate token.reload.dbsc_challenges.find_by(purpose: "registration").challenge, :present?

    proof = JWT.encode(payload, key, "ES256", { "typ" => "dbsc+jwt", "jwk" => jwk.export })
    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) },
    )

    assert_equal 201, browser.response.status
    assert_predicate browser.response.cookies[AuthenticationCookieName.dbsc], :present?
    assert_equal ClientTokenDbscStatus::ACTIVE, token.reload.user_token_dbsc_status_id
    assert_nil token.dbsc_challenges.find_by(purpose: "registration")

    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) },
    )

    assert_equal 422, browser.response.status
    assert_equal "already_bound", browser.response.parsed_body.fetch("error_code")
    assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
  end

  test "Visa ORG DBSC registration accepts a session-bound proof and rejects a wrong audience" do
    device = OperatorDeviceSession.create!(subject_public_id: "operator-dbsc")
    token = OperatorToken.create!(
      authentication_epoch: 0, subject_public_id: device.subject_public_id,
      device_session: device,
    )
    token.dbsc_challenges.create!(
      purpose: "registration", challenge: SecureRandom.hex(16),
      expires_at: OperatorToken.database_now + DbscProofVerifier::CHALLENGE_TTL,
    )
    browser = open_session
    host = ENV.fetch("PUBLIC_VISA_STAFF_URL")
    browser.host!(host)
    browser.https!
    browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    key = OpenSSL::PKey::EC.generate("prime256v1")
    jwk = JWT::JWK.new(key, use: "sig", kid: SecureRandom.uuid)
    wrong_host = ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    payload = { "jti" => token.reload.dbsc_challenges.find_by(purpose: "registration").challenge,
                "aud" => "https://#{wrong_host}/dbsc/session",
                "iat" => Time.current.to_i, }
    proof = JWT.encode(payload, key, "ES256", { "typ" => "dbsc+jwt", "jwk" => jwk.export })
    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) },
    )

    assert_equal 422, browser.response.status
    assert_equal "audience_mismatch", browser.response.parsed_body.fetch("error_code")
    assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
    assert_predicate token.reload.dbsc_challenges.find_by(purpose: "registration").challenge, :present?

    payload["aud"] = "https://#{host}/dbsc/session"
    wrong_key = OpenSSL::PKey::EC.generate("prime256v1")
    forged = JWT.encode(payload, wrong_key, "ES256", { "typ" => "dbsc+jwt", "jwk" => jwk.export })
    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(forged) },
    )

    assert_equal 422, browser.response.status
    assert_equal "invalid_proof", browser.response.parsed_body.fetch("error_code")
    assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
    assert_predicate token.reload.dbsc_challenges.find_by(purpose: "registration").challenge, :present?

    proof = JWT.encode(payload, key, "ES256", { "typ" => "dbsc+jwt", "jwk" => jwk.export })
    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) },
    )

    assert_equal 201, browser.response.status
    assert_predicate browser.response.cookies[AuthenticationCookieName.dbsc], :present?
    assert_equal OperatorTokenDbscStatus::ACTIVE, token.reload.staff_token_dbsc_status_id
    assert_nil token.dbsc_challenges.find_by(purpose: "registration")

    browser.post(
      "/dbsc/session",
      params: {},
      as: :json,
      headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) },
    )

    assert_equal 422, browser.response.status
    assert_equal "already_bound", browser.response.parsed_body.fetch("error_code")
    assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
  end

  test "the Visa hosts route nothing at the root" do
    %w(visa.umaxica.app visa.umaxica.org visa.app.localhost visa.org.localhost).each do |host|
      host! host
      get "/", params: { ri: "jp" }

      assert_response :not_found
      assert_nil response.headers["Set-Cookie"]
    end
  end

  test "the corporate Visa host and look-alike hosts remain unknown" do
    # two.md WU-3: the corporate host owns no OIDC protocol, so it claims no root either.
    %w(visa.umaxica.com visa.com.localhost
       visa.umaxica.app.example visa.umaxica.com.example visa.umaxica.org.example).each do |host|
      host! host
      get "/"

      assert_response :not_found
      assert_equal "unknown_host", response.parsed_body.fetch("error")
    end
  end
end
