# frozen_string_literal: true

require "test_helper"
require_relative "../support/dbsc_registration_challenge_helper"

class VisaRootsTest < ActionDispatch::IntegrationTest
  include DbscRegistrationChallengeHelper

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
      assert_equal "invalid_registration_value", browser.response.parsed_body.fetch("error_code")
      assert_not browser.response.cookies.key?(AuthenticationCookieName.dbsc)
    end
  end

  [
    ["client", ClientToken, Visa::App::Dbsc::SessionsController],
    ["operator", OperatorToken, Visa::Org::Dbsc::SessionsController],
  ].each do |realm, token_class, controller|
    test "Visa #{realm} registers with Strict cookies omitted and renews only the matching DBSC session" do
      host = OidcIssuer.host_for_resource_type(realm)
      browser = dbsc_browser(host)
      root = dbsc_root(token_class)
      refresh = root.rotate_refresh_token!
      value = stage_dbsc_registration(root)
      key = OpenSSL::PKey::EC.generate("prime256v1")
      proof = dbsc_proof(host, value, key, registration: true)
      original_forgery_setting = controller.allow_forgery_protection
      controller.allow_forgery_protection = true

      # Rack does not enforce SameSite. Omit root cookies as on a cross-site sign-in return.
      dbsc_post(browser, host, proof:, fetch_site: "cross-site")

      assert_equal 403, browser.response.status
      assert_not root.reload.binding_method_dbsc?

      dbsc_post(browser, host, proof:)

      assert_equal 201, browser.response.status
      assert_predicate root.reload, :binding_method_dbsc?
      assert_not root.dbsc_challenges.exists?(purpose: "registration")
      assert_nil browser.cookies[AuthenticationCookieName.refresh]
      previous_digest = root.dbsc_credential.secret_digest

      dbsc_post(browser, host, proof:)

      assert_equal 422, browser.response.status
      assert_equal "already_bound", browser.response.parsed_body.fetch("error_code")
      assert_equal previous_digest, root.dbsc_credential.reload.secret_digest
      assert_nil browser.response.headers["Set-Cookie"]

      browser.cookies[AuthenticationCookieName.refresh] = refresh
      stale_id = SecureRandom.urlsafe_base64(24)
      dbsc_post(browser, host, session_id: stale_id)

      assert_dbsc_termination(browser, stale_id)
      assert_not root.dbsc_challenges.exists?(purpose: "renewal")
      assert_equal previous_digest, root.dbsc_credential.reload.secret_digest

      dbsc_post(browser, host, session_id: root.dbsc_session_id)

      assert_equal 403, browser.response.status
      nonce = browser.response.headers.fetch("Secure-Session-Challenge")[/\A"([^"]+)"/, 1]
      dbsc_post(browser, host, session_id: root.dbsc_session_id, proof: dbsc_proof(host, nonce, key))

      assert_equal 204, browser.response.status
      assert_not_equal previous_digest, root.dbsc_credential.reload.secret_digest
      assert_nil root.reload.rotated_at
    ensure
      controller.allow_forgery_protection = original_forgery_setting unless original_forgery_setting.nil?
    end
  end

  test "Visa ends a stale DBSC session for an unbound root without minting any cookie" do
    host = OidcIssuer.host_for_resource_type("client")
    browser = dbsc_browser(host)
    root = dbsc_root(ClientToken)
    browser.cookies[AuthenticationCookieName.refresh] = root.rotate_refresh_token!
    session_id = SecureRandom.urlsafe_base64(24)
    before = root.reload.attributes
    logged = []
    Rails.logger.stub(:info, ->(message = nil) { logged << message.to_s }) do
      dbsc_post(browser, host, session_id:)
    end

    assert_dbsc_termination(browser, session_id)
    assert_equal before, root.reload.attributes
    assert_nil root.dbsc_credential
    assert_empty root.dbsc_challenges
    refusal = logged.find { |line| line.include?("dbsc.verification.refused") }

    assert_includes refusal, "stale_session_id"
    assert_not_includes refusal, session_id
  end

  test "Visa refuses DBSC registration for a rotated or revoked root even without root cookies" do
    host = OidcIssuer.host_for_resource_type("client")
    browser = dbsc_browser(host)
    key = OpenSSL::PKey::EC.generate("prime256v1")
    [:rotated_at, :revoked].each do |state|
      root = dbsc_root(ClientToken)
      root.rotate_refresh_token!
      value = stage_dbsc_registration(root)
      if state == :rotated_at
        rotation = ClientToken.rotate_refresh!(presented_refresh_digest: root.refresh_token_digest)

        assert_equal :rotated, rotation.fetch(:status)
      else
        root.revoke!
      end
      dbsc_post(browser, host, proof: dbsc_proof(host, value, key, registration: true))

      assert_equal 422, browser.response.status
      assert_equal "inactive_root", browser.response.parsed_body.fetch("error_code")
      assert_not root.reload.binding_method_dbsc?
      assert_nil root.dbsc_credential
      assert_nil browser.response.headers["Set-Cookie"]
    end
  end

  test "Visa refuses a DBSC registration value addressed to a different root or in conflict with its cookies" do
    host = OidcIssuer.host_for_resource_type("client")
    browser = dbsc_browser(host)
    root = dbsc_root(ClientToken)
    refresh = root.rotate_refresh_token!
    other = dbsc_root(ClientToken)
    other_refresh = other.rotate_refresh_token!
    value = stage_dbsc_registration(root)
    stage_dbsc_registration(other)
    key = OpenSSL::PKey::EC.generate("prime256v1")
    wrong_value = value.sub(root.public_id, other.public_id)
    dbsc_post(browser, host, proof: dbsc_proof(host, wrong_value, key, registration: true))

    assert_equal 422, browser.response.status
    assert_equal "challenge_mismatch", browser.response.parsed_body.fetch("error_code")

    browser.cookies[AuthenticationCookieName.refresh] = other_refresh
    proof = dbsc_proof(host, value, key, registration: true)
    dbsc_post(browser, host, proof:)

    assert_equal 422, browser.response.status
    assert_equal "credential_mismatch", browser.response.parsed_body.fetch("error_code")
    assert_not root.reload.binding_method_dbsc?
    assert_not other.reload.binding_method_dbsc?
    assert_nil browser.response.headers["Set-Cookie"]

    browser.cookies[AuthenticationCookieName.refresh] = refresh
    browser.cookies[AuthenticationCookieName.access] = dbsc_access_cookie(other)
    dbsc_post(browser, host, proof:)

    assert_equal 422, browser.response.status
    assert_equal "credential_mismatch", browser.response.parsed_body.fetch("error_code")
    assert_not root.reload.binding_method_dbsc?
    assert_not other.reload.binding_method_dbsc?
    assert_nil browser.response.headers["Set-Cookie"]
  end

  test "Visa APP and ORG automatic refresh advertise realm-local DBSC registration" do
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
      host = configuration.fetch(:host)
      browser = open_session
      browser.host!(host)
      browser.https!
      browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!

      browser.post("/oidc/logout", params: { ri: "jp" })

      assert_equal 200, browser.response.status, host
      replacement = configuration.fetch(:token_class).find(device.reload.current_refresh_token_id)

      assert_not_equal token.id, replacement.id

      registration = browser.response.headers[AuthIoKeys::Headers::SECURE_DBSC_REGISTRATION]

      assert_predicate registration, :present?, host
      assert_equal registration, browser.response.headers[AuthIoKeys::Headers::DBSC_REGISTRATION], host
      assert_includes registration, "(ES256 RS256);", host
      assert_includes registration, 'path="/dbsc/session"', host
      value = registration[/challenge="([^"]+)"/, 1]
      stored_digest = replacement.dbsc_challenges.find_by!(purpose: "registration").challenge

      assert_equal OpenSSL::Digest::SHA256.hexdigest(value), stored_digest, host

      # Rack does not enforce SameSite. Use a fresh jar to model the root cookies being withheld.
      without_root_cookies = dbsc_browser(host)
      key = OpenSSL::PKey::EC.generate("prime256v1")
      dbsc_post(without_root_cookies, host, proof: dbsc_proof(host, value, key, registration: true))

      assert_equal 201, without_root_cookies.response.status, host
      assert_predicate replacement.reload, :binding_method_dbsc?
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
            expires_at = now + Rational(offset, 1_000_000)
            nonce =
              if purpose == "registration"
                stage_dbsc_registration(token, expires_at: expires_at)
              else
                token.dbsc_challenges.create!(
                  purpose: "renewal", challenge: SecureRandom.hex(16), expires_at: expires_at,
                ).challenge
              end
            browser = open_session
            host = ENV.fetch(host_key)
            browser.host!(host)
            browser.https!
            browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
            proof = JWT.encode(
              { "jti" => nonce, "aud" => "https://#{host}/dbsc/session" },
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
    registration = stage_dbsc_registration(token, expires_at: ClientToken.database_now + DbscProofVerifier::CHALLENGE_TTL)
    browser = open_session
    host = ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    browser.host!(host)
    browser.https!
    browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    key = OpenSSL::PKey::EC.generate("prime256v1")
    jwk = JWT::JWK.new(key, use: "sig", kid: SecureRandom.uuid)
    wrong_host = ENV.fetch("PUBLIC_VISA_STAFF_URL")
    payload = { "jti" => registration,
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
    registration = stage_dbsc_registration(token, expires_at: OperatorToken.database_now + DbscProofVerifier::CHALLENGE_TTL)
    browser = open_session
    host = ENV.fetch("PUBLIC_VISA_STAFF_URL")
    browser.host!(host)
    browser.https!
    browser.cookies[AuthenticationCookieName.refresh] = token.rotate_refresh_token!
    key = OpenSSL::PKey::EC.generate("prime256v1")
    jwk = JWT::JWK.new(key, use: "sig", kid: SecureRandom.uuid)
    wrong_host = ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    payload = { "jti" => registration,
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

  private

  def dbsc_browser(host)
    open_session.tap do |browser|
      browser.host!(host)
      browser.https!
    end
  end

  def dbsc_root(token_class)
    token_class.create!(authentication_epoch: 0, subject_public_id: PublicId.generate)
  end

  def dbsc_proof(host, value, key, registration: false)
    header = { "typ" => "dbsc+jwt" }
    header["jwk"] = JWT::JWK.new(key).export if registration
    JWT.encode({ "jti" => value, "aud" => "https://#{host}/dbsc/session" }, key, "ES256", header)
  end

  def dbsc_access_cookie(root)
    claims = AuthorizationTokenClaims.build(
      resource: nil, subject: root.subject_public_id, resource_type: "client",
      issued_at: Time.current, access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
      oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
    )
    JitSecurityJwtKeyring.encode(
      claims, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
              issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
    )
  end

  def dbsc_post(browser, host, proof: nil, session_id: nil, fetch_site: "same-origin")
    headers = { "Origin" => "https://#{host}", "Sec-Fetch-Site" => fetch_site }
    headers["Sec-Secure-Session-Id"] = session_id if session_id
    headers["Secure-Session-Response"] = proof if proof
    browser.post("/dbsc/session", as: :json, headers: headers)
  end

  def assert_dbsc_termination(browser, session_id)
    assert_equal 200, browser.response.status
    assert_equal({ "session_identifier" => session_id, "continue" => false }, browser.response.parsed_body)
    assert_nil browser.response.headers["Secure-Session-Challenge"]
    assert_nil browser.response.headers["Set-Cookie"]
  end
end
