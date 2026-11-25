# frozen_string_literal: true

require "test_helper"

class OpBrowserSessionRequestTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  setup { https! }

  test "each Visa surface reports the real root owner without a retired actor" do
    [["client", ClientToken, :subject_public_id, "PRIVATE_VISA_SERVICE_URL", :visa_app_edge_v0_token_check_path],
     ["operator", OperatorToken, :subject_public_id, "PRIVATE_VISA_STAFF_URL",
      :visa_org_edge_v0_token_check_path,],].each do |type, klass, owner_key, host_key, route|
      root = klass.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      host! ENV.fetch(host_key)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: root[owner_key].to_s, resource_type: type,
        issued_at: Time.current, access_token_ttl: 60.seconds,
        session_public_id: root.device_session.public_id, oidc_jti: root.oidc_jti,
        authentication_context: "normal",
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      install_browser_cookie(AuthenticationCookieName.access, credential, ENV.fetch(host_key))

      writes = []
      listener =
        ->(_name, _start, _finish, _id, event) do
          writes << event.fetch(:sql) if event.fetch(:sql).match?(/\A\s*(?:INSERT|UPDATE|DELETE)\b/i)
        end
      ActiveSupport::Notifications.subscribed(listener, "sql.active_record") do
        get public_send(route), as: :json
      end

      assert_response :ok
      assert_same true, response.parsed_body.fetch("authenticated")
      assert_equal root[owner_key], response.parsed_body.fetch("id")
      assert_equal type, response.parsed_body.fetch("type")
      assert_equal root.device_session.public_id, response.parsed_body.fetch("sid")
      assert_empty writes, "browser status GET must not mint a DBSC challenge or mutate session state"
      root.revoke!
      get public_send(route), as: :json

      assert_response :unauthorized
      assert_equal({ "authenticated" => false }, response.parsed_body)
    end
  end

  test "browser refresh rotates the verified root and preserves the public JWT subject" do
    [["client", ClientToken, :subject_public_id, "PRIVATE_VISA_SERVICE_URL", :visa_app_edge_v0_token_refresh_path],
     ["operator", OperatorToken, :subject_public_id, "PRIVATE_VISA_STAFF_URL",
      :visa_org_edge_v0_token_refresh_path,],].each do |type, klass, owner_key, host_key, route|
      root = klass.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      host! ENV.fetch(host_key)
      install_browser_cookie(AuthenticationCookieName.refresh, root.rotate_refresh_token!, ENV.fetch(host_key))

      post public_send(route), as: :json

      assert_response :ok
      assert_same true, response.parsed_body.fetch("refreshed")
      assert_predicate root.reload.rotated_at, :present?
      replacement = klass.find(root.device_session.reload.current_refresh_token_id)

      assert_not_equal root.id, replacement.id
      payload = SecurityJwtAuthAccessTokenCodec.decode(
        cookies[AuthenticationCookieName.access], host: ENV.fetch(host_key), resource_type: type,
                                                  jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )

      assert_equal root[owner_key].to_s, payload.fetch("sub")
      assert_equal root.device_session.public_id, payload.fetch("sid")
      assert_equal replacement.oidc_jti, payload.fetch("jti")
    end
  end

  test "a verified DPoP-bound browser refresh without proof refuses before rotation" do
    root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    root.update!(dpop_jkt: "required-thumbprint")
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
    install_browser_cookie(
      AuthenticationCookieName.refresh, root.rotate_refresh_token!,
      ENV.fetch("PRIVATE_VISA_SERVICE_URL"),
    )

    post visa_app_edge_v0_token_refresh_path, as: :json

    assert_response :unauthorized
    assert_equal "invalid_refresh_token", response.parsed_body.fetch("error_code")
    assert_nil root.reload.rotated_at
    assert_predicate root, :revoked?
  end

  test "DBSC registration does not trust a public ID with an incorrect refresh verifier" do
    root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    secret = root.rotate_refresh_token!
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
    install_browser_cookie(
      AuthenticationCookieName.refresh, secret.sub(/.$/, secret.end_with?("x") ? "y" : "x"),
      ENV.fetch("PRIVATE_VISA_SERVICE_URL"),
    )
    before = root.attributes

    post visa_app_dbsc_session_path, as: :json

    assert_response :unprocessable_content
    assert_equal before, root.reload.attributes
  end

  test "status advertises only an existing live DBSC challenge without writing at its expiry boundary" do
    root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    now = ClientToken.database_now
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
    payload = AuthorizationTokenClaims.build(
      resource: nil, subject: root.subject_public_id.to_s, resource_type: "client",
      issued_at: now, access_token_ttl: 60.seconds,
      session_public_id: root.device_session.public_id, oidc_jti: root.oidc_jti,
      authentication_context: "normal",
    )
    credential = JitSecurityJwtKeyring.encode(
      payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
               issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
    )
    install_browser_cookie(AuthenticationCookieName.access, credential, ENV.fetch("PRIVATE_VISA_SERVICE_URL"))
    travel_to(now, with_usec: true) do
      [[-1, false], [0, false], [1, true]].each do |microseconds, live|
        root.dbsc_challenges.find_or_initialize_by(purpose: "registration").update!(
          challenge: "existing-registration-challenge",
          expires_at: now + Rational(microseconds, 1_000_000),
        )
        before = root.attributes

        get visa_app_edge_v0_token_check_path, as: :json

        assert_response :ok
        assert_equal live, response.headers[AuthIoKeys::Headers::DBSC_REGISTRATION].present?
        assert_equal before, root.reload.attributes
      end
    end
  end

  test "DBSC registration binds an existing verified OP root using a real proof signature" do
    root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    root.dbsc_challenges.create!(purpose: "registration", challenge: "registration-challenge", expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
    install_browser_cookie(
      AuthenticationCookieName.refresh, root.rotate_refresh_token!,
      ENV.fetch("PRIVATE_VISA_SERVICE_URL"),
    )
    key = OpenSSL::PKey::EC.generate("prime256v1")
    proof = JWT.encode(
      { "jti" => root.dbsc_challenges.find_by(purpose: "registration").challenge,
        "aud" => visa_app_dbsc_session_url,
        "iat" => Time.current.to_i, },
      key, "ES256", { "typ" => "dbsc+jwt", "jwk" => JWT::JWK.new(key).export },
    )

    post visa_app_dbsc_session_path,
         headers: { AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof) }, as: :json

    assert_response :created
    assert_predicate root.reload, :binding_method_dbsc?
    assert_predicate root, :dbsc_status_active?
    assert_equal root.dbsc_session_id, response.parsed_body.fetch("session_identifier")
    assert_predicate cookies[AuthenticationCookieName.dbsc], :present?
    assert_not_equal root.dbsc_session_id, cookies[AuthenticationCookieName.dbsc]
    assert_equal SHA3::Digest::SHA3_384.digest(cookies[AuthenticationCookieName.dbsc]),
                 root.dbsc_credential.secret_digest
    assert_nil root.dbsc_challenges.find_by(purpose: "registration")
  end

  test "DBSC registration never restores binding authority to a stopped root" do
    root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    root.dbsc_challenges.create!(purpose: "registration", challenge: "stopped-registration", expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)
    secret = root.rotate_refresh_token!
    OpAuthorityStopCommitter.stop_root(
      root: root, cause: "risk", principal_public_id: root.subject_public_id,
      authority_evidence_ref: "dbsc-registration-stop-test",
    )
    before = root.reload.attributes
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
    install_browser_cookie(AuthenticationCookieName.refresh, secret, ENV.fetch("PRIVATE_VISA_SERVICE_URL"))

    post visa_app_dbsc_session_path, as: :json

    assert_response :unprocessable_content
    assert_equal before, root.reload.attributes
    assert_predicate root, :revoked?
  end

  test "DBSC registration cannot replace a bound key and the bound device still renews in each realm" do
    [[ClientToken, "PRIVATE_VISA_SERVICE_URL", visa_app_dbsc_session_path,
      :user_token_binding_method_id, ClientTokenBindingMethod::DBSC, :user_token_dbsc_status_id, ClientTokenDbscStatus::ACTIVE,],
     [OperatorToken, "PRIVATE_VISA_STAFF_URL", visa_org_dbsc_session_path,
      :staff_token_binding_method_id, OperatorTokenBindingMethod::DBSC,
      :staff_token_dbsc_status_id, OperatorTokenDbscStatus::ACTIVE,],].each do |configuration|
      klass, host_key, dbsc_path, binding_key, binding, status_key, status = configuration
      root = klass.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if klass == OperatorToken
      host! ENV.fetch(host_key)
      secret = root.rotate_refresh_token!
      bound_key = OpenSSL::PKey::EC.generate("prime256v1")
      session_id = SecureRandom.uuid
      root.update!(
        binding_key => binding, status_key => status,
        :dbsc_session_id => session_id, :dbsc_public_key => JWT::JWK.new(bound_key).export,
      )
      root.dbsc_challenges.create!(purpose: "renewal", challenge: "bound-session-challenge", expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)
      previous_cookie = SecureRandom.urlsafe_base64(32)
      credential = root.create_dbsc_credential!(
        secret_digest: SHA3::Digest::SHA3_384.digest(previous_cookie), expires_at: 1.minute.from_now,
      )
      previous_digest = credential.secret_digest
      binding_attributes = root.reload.attributes.slice(
        binding_key.to_s, status_key.to_s, "dbsc_session_id", "dbsc_public_key",
      )
      install_browser_cookie(AuthenticationCookieName.refresh, secret, ENV.fetch(host_key))
      audience = "https://#{ENV.fetch(host_key)}#{dbsc_path}"
      replacement_key = OpenSSL::PKey::EC.generate("prime256v1")
      replacement_proof = JWT.encode(
        { "jti" => root.dbsc_challenges.find_by(purpose: "renewal").challenge,
          "aud" => audience,
          "iat" => Time.current.to_i, },
        replacement_key, "ES256", { "typ" => "dbsc+jwt", "jwk" => JWT::JWK.new(replacement_key).export },
      )

      post dbsc_path, headers: {
        AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(replacement_proof),
      }, as: :json

      assert_response :unprocessable_content
      assert_equal "already_bound", response.parsed_body.fetch("error_code")
      assert_equal binding_attributes, root.reload.attributes.slice(*binding_attributes.keys)
      assert_predicate root, :active_status?
      assert_equal previous_digest, credential.reload.secret_digest
      assert_not Array(response.headers["set-cookie"]).join("\n").include?("#{AuthenticationCookieName.dbsc}="),
                 "a refused registration must not issue a DBSC cookie"

      registration = root.dbsc_challenges.create!(
        purpose: "registration", challenge: "registration-only", expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now,
      )
      refresh_digest = root.refresh_token_digest
      [nil, "https://wrong.example/dbsc/session"].each do |claimed_audience|
        claims = { "jti" => "bound-session-challenge" }
        claims["aud"] = claimed_audience if claimed_audience
        proof = JWT.encode(claims, bound_key, "ES256", { "typ" => "dbsc+jwt" })
        post dbsc_path, headers: {
          "Sec-Secure-Session-Id" => DbscHeaderSerializer.string(session_id),
          AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof),
        }, as: :json

        assert_response :unprocessable_content
        assert_equal(
          claimed_audience ? "audience_mismatch" : "missing_audience",
          response.parsed_body.fetch("error_code"),
        )
        assert_equal previous_digest, credential.reload.secret_digest
        assert_equal refresh_digest, root.reload.refresh_token_digest
        assert root.dbsc_challenges.exists?(purpose: "renewal")
      end
      other_root = klass.find(ActiveRecord::FixtureSet.identify(:two))
      other_challenge = other_root.dbsc_challenges.create!(
        purpose: "renewal", challenge: "other-root-challenge", expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now,
      )
      [
        [registration.challenge, session_id, bound_key, {}, :unprocessable_content],
        [other_challenge.challenge, session_id, bound_key, {}, :unprocessable_content],
        ["bound-session-challenge", "another-session", bound_key, {}, :forbidden],
        ["bound-session-challenge", session_id, replacement_key, {}, :unprocessable_content],
        ["bound-session-challenge", session_id, bound_key, { "jwk" => JWT::JWK.new(bound_key).export },
         :unprocessable_content,],
      ].each do |nonce, identifier, signing_key, extra_headers, status_code|
        proof = JWT.encode(
          { "jti" => nonce, "aud" => audience },
          signing_key, "ES256", { "typ" => "dbsc+jwt" }.merge(extra_headers),
        )
        post dbsc_path, headers: {
          "Sec-Secure-Session-Id" => DbscHeaderSerializer.string(identifier),
          AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(proof),
        }, as: :json

        assert_response status_code
        assert_equal refresh_digest, root.reload.refresh_token_digest
        assert_nil root.rotated_at
        assert_equal previous_digest, credential.reload.secret_digest
        assert_equal binding_attributes, root.attributes.slice(*binding_attributes.keys)
      end

      renewal_proof = JWT.encode(
        { "jti" => root.dbsc_challenges.find_by(purpose: "renewal").challenge,
          "aud" => audience, },
        bound_key, "ES256", { "typ" => "dbsc+jwt" },
      )

      post dbsc_path, headers: {
        "Sec-Secure-Session-Id" => DbscHeaderSerializer.string(session_id),
        AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(renewal_proof),
      }, as: :json

      assert_response :no_content, "renewal with the bound key must still succeed for #{klass.name}"
      cookie = cookies[AuthenticationCookieName.dbsc]

      assert_predicate cookie, :present?
      assert_not_equal session_id, cookie
      assert_not_equal previous_cookie, cookie
      assert_equal SHA3::Digest::SHA3_384.digest(cookie), credential.reload.secret_digest
      assert_equal binding_attributes, root.reload.attributes.slice(*binding_attributes.keys)

      post dbsc_path, headers: {
        "Sec-Secure-Session-Id" => DbscHeaderSerializer.string(session_id),
        AuthIoKeys::Headers::SECURE_DBSC_RESPONSE => DbscHeaderSerializer.string(renewal_proof),
      }, as: :json

      assert_response :unprocessable_content
      assert_equal "missing_challenge", response.parsed_body.fetch("error_code")
      assert_equal registration.id, root.dbsc_challenges.find_by(purpose: "registration").id
    end
  end

  [[-1, false], [0, true], [1, true]].each do |microseconds, allowed|
    test "browser refresh idle boundary #{microseconds} microseconds preserves the inclusive limit" do
      root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      now = ClientToken.database_now
      host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
      travel_to(now, with_usec: true) do
        install_browser_cookie(
          AuthenticationCookieName.refresh, root.rotate_refresh_token!, ENV.fetch("PRIVATE_VISA_SERVICE_URL"),
        )
        root.update!(last_used_at: now - SecurityTokenLifetimes::CLIENT_IDLE_TTL + Rational(microseconds, 1_000_000))

        post visa_app_edge_v0_token_refresh_path, as: :json

        assert_response allowed ? :ok : :unauthorized
        assert_equal allowed, root.reload.rotated_at.present?
        assert_equal !allowed, root.revoked?
      end
    end
  end

  test "browser refresh refuses missing and body transports without changing its root" do
    root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
    secret = root.rotate_refresh_token!
    before = root.attributes
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")

    post visa_app_edge_v0_token_refresh_path, as: :json

    assert_response :bad_request
    assert_equal "missing_refresh_token", response.parsed_body.fetch("error_code")
    post visa_app_edge_v0_token_refresh_path, params: { refresh_token: secret }, as: :json

    assert_response :bad_request
    assert_equal "invalid_refresh_transport", response.parsed_body.fetch("error_code")
    assert_equal before, root.reload.attributes
  end

  test "missing network HMAC configuration fails before browser credential rotation" do
    root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
    host! ENV.fetch("PRIVATE_VISA_SERVICE_URL")
    install_browser_cookie(
      AuthenticationCookieName.refresh, root.rotate_refresh_token!, ENV.fetch("PRIVATE_VISA_SERVICE_URL"),
    )
    before = root.attributes
    current_root_id = root.device_session.current_refresh_token_id
    # This replaces the configuration adapter's value, not HMAC or rotation behavior.
    Rails.app.creds.stub(:option, nil) do
      post visa_app_edge_v0_token_refresh_path, as: :json
    end

    assert_response :internal_server_error
    assert_equal before, root.reload.attributes
    assert_equal current_root_id, root.device_session.reload.current_refresh_token_id
  end

  test "root DBSC refresh preserves binding without consuming a renewal challenge or requiring a JWT" do
    [[ClientToken, "PRIVATE_VISA_SERVICE_URL", :visa_app_edge_v0_token_refresh_path,
      :user_token_binding_method_id, ClientTokenBindingMethod::DBSC, :user_token_dbsc_status_id, ClientTokenDbscStatus::ACTIVE,],
     [OperatorToken, "PRIVATE_VISA_STAFF_URL", :visa_org_edge_v0_token_refresh_path,
      :staff_token_binding_method_id, OperatorTokenBindingMethod::DBSC,
      :staff_token_dbsc_status_id, OperatorTokenDbscStatus::ACTIVE,],].each do |configuration|
      klass, host_key, refresh_path, binding_key, binding, status_key, status = configuration
      root = klass.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      host! ENV.fetch(host_key)
      secret = root.rotate_refresh_token!
      key = OpenSSL::PKey::EC.generate("prime256v1")
      session_id = SecureRandom.uuid
      root.update!(
        binding_key => binding, status_key => status,
        :dbsc_session_id => session_id, :dbsc_public_key => JWT::JWK.new(key).export,
      )
      renewal = root.dbsc_challenges.create!(purpose: "renewal", challenge: "device-bound-refresh", expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)
      device = root.device_session
      device.update!(dbsc_bound_at: Time.current, dbsc_session_id_digest: "historical-digest")
      install_browser_cookie(AuthenticationCookieName.refresh, secret, ENV.fetch(host_key))
      dbsc_cookie = SecureRandom.urlsafe_base64(32)
      credential = root.create_dbsc_credential!(
        secret_digest: SHA3::Digest::SHA3_384.digest(dbsc_cookie), expires_at: 1.minute.from_now,
      )
      install_browser_cookie(AuthenticationCookieName.dbsc, dbsc_cookie, ENV.fetch(host_key))
      count = klass.count

      post "#{public_send(refresh_path)}?ri=jp&lx=en", as: :json

      assert_response :ok
      assert_same true, response.parsed_body.fetch("refreshed")
      assert_predicate root.reload.rotated_at, :present?
      assert_equal count + 1, klass.count
      replacement = klass.find(device.reload.current_refresh_token_id)

      assert_predicate replacement, :active_status?
      assert_equal binding, replacement[binding_key]
      assert_equal status, replacement[status_key]
      assert_equal session_id, replacement.dbsc_session_id
      assert_equal root.dbsc_public_key, replacement.dbsc_public_key
      assert_equal renewal.challenge, replacement.dbsc_challenges.find_by!(purpose: "renewal").challenge
      assert_equal "historical-digest", device.dbsc_session_id_digest
      assert_predicate device, :usable?
      assert_equal dbsc_cookie, cookies[AuthenticationCookieName.dbsc]
      assert_equal credential.expires_at, replacement.dbsc_credential.expires_at
      assert_equal credential.secret_digest, replacement.dbsc_credential.secret_digest
      assert_nil root.reload.dbsc_credential
      assert_not_equal secret, cookies[AuthenticationCookieName.refresh]
      assert_predicate cookies[AuthenticationCookieName.access], :present?
    end
  end

  {
    current_before_expiry: [1, true],
    current_at_expiry: [0, false],
    current_after_expiry: [-1, false],
    previous_secret: [1, false],
    session_identifier: [1, false],
    missing_cookie: [1, false],
    missing_credential: [1, false],
  }.each do |scenario, (microseconds, allowed)|
    test "bound browser refresh checks #{scenario} in both Visa realms" do
      [
        [ClientToken, "PRIVATE_VISA_SERVICE_URL", :visa_app_edge_v0_token_refresh_path,
         :user_token_binding_method_id, ClientTokenBindingMethod::DBSC,
         :user_token_dbsc_status_id, ClientTokenDbscStatus::ACTIVE,],
        [OperatorToken, "PRIVATE_VISA_STAFF_URL", :visa_org_edge_v0_token_refresh_path,
         :staff_token_binding_method_id, OperatorTokenBindingMethod::DBSC,
         :staff_token_dbsc_status_id, OperatorTokenDbscStatus::ACTIVE,],
      ].each do |klass, host_key, refresh_route, binding_key, binding, status_key, status|
        host = ENV.fetch(host_key)
        host! host
        root = klass.find(ActiveRecord::FixtureSet.identify(:one))
        session_id = SecureRandom.uuid
        current_cookie = SecureRandom.urlsafe_base64(32)
        travel_to(klass.database_now, with_usec: true) do
          install_browser_cookie(AuthenticationCookieName.refresh, root.rotate_refresh_token!, host)
          root.update!(
            binding_key => binding, status_key => status, :dbsc_session_id => session_id,
            :dbsc_public_key => JWT::JWK.new(OpenSSL::PKey::EC.generate("prime256v1")).export,
          )
          unless scenario == :missing_credential
            root.create_dbsc_credential!(
              secret_digest: SHA3::Digest::SHA3_384.digest(current_cookie),
              expires_at: Time.current + Rational(microseconds, 1_000_000),
            )
          end
          cookie =
            case scenario
            when :session_identifier then session_id
            when :previous_secret then SecureRandom.urlsafe_base64(32)
            else current_cookie
            end
          install_browser_cookie(AuthenticationCookieName.dbsc, cookie, host) unless scenario == :missing_cookie

          post public_send(refresh_route), as: :json

          assert_response allowed ? :ok : :unauthorized
          assert_equal allowed, root.reload.rotated_at.present?
          assert_equal !allowed, root.revoked?
        end
      end
    end
  end

  %i(ignored invalid expired cross_site).each do |registration|
    test "unbound App and Org roots refresh through registration expiry after a #{registration} offer" do
      [
        [ClientToken, Visa::App::Dbsc::SessionsController, "PRIVATE_VISA_SERVICE_URL",
         :visa_app_dbsc_session_path, :visa_app_edge_v0_token_refresh_path,],
        [OperatorToken, Visa::Org::Dbsc::SessionsController, "PRIVATE_VISA_STAFF_URL",
         :visa_org_dbsc_session_path, :visa_org_edge_v0_token_refresh_path,],
      ].each do |klass, controller, host_key, dbsc_route, refresh_route|
        host = ENV.fetch(host_key)
        host!(host)
        root = klass.find(ActiveRecord::FixtureSet.identify(:one))
        root.update!(authentication_context: "normal") if root.is_a?(OperatorToken)
        device = root.device_session_record
        device.update!(dbsc_bound_at: Time.current, dbsc_session_id_digest: "historical-digest")
        now = Time.current.change(usec: 0)

        travel_to(now) do
          install_browser_cookie(AuthenticationCookieName.refresh, root.rotate_refresh_token!, host)
          expiry = (registration == :expired) ? Time.current : DbscProofVerifier::CHALLENGE_TTL.from_now
          challenge = root.dbsc_challenges.create!(
            purpose: "registration", challenge: SecureRandom.hex(16),
            expires_at: expiry,
          )
          attempt_unbound_registration(
            controller, public_send(dbsc_route), challenge, host,
            registration,
          ) unless registration == :ignored

          assert_not root.reload.binding_method_dbsc?
          assert_nil root.dbsc_credential
        end

        absolute_expiry = root.absolute_session_expiry
        [-1, 0, 1].each do |microseconds|
          travel_to(now + DbscProofVerifier::CHALLENGE_TTL + Rational(microseconds, 1_000_000), with_usec: true) do
            post(public_send(refresh_route), as: :json)

            assert_response :ok
            assert_same true, response.parsed_body.fetch("refreshed")
            assert_not response.cookies.key?(AuthenticationCookieName.dbsc)
            replacement = klass.find(device.reload.current_refresh_token_id)

            assert_equal absolute_expiry, replacement.absolute_session_expiry
            assert_not replacement.binding_method_dbsc?
            assert_not replacement.revoked?
          end
        end
      end
    end
  end

  test "invalid and expired browser refresh tokens clear OP cookies and the Rails session in both realms" do
    [
      [ClientToken, "PRIVATE_VISA_SERVICE_URL", :visa_app_edge_v0_token_refresh_path],
      [OperatorToken, "PRIVATE_VISA_STAFF_URL", :visa_org_edge_v0_token_refresh_path],
    ].each do |klass, host_key, refresh_route|
      [
        [:invalid, "unrecognized-refresh-token"],
        [:expired, nil],
      ].each do |scenario, supplied_secret|
        host = ENV.fetch(host_key)
        host! host
        get "/"
        session[:refresh_boundary_marker] = "preexisting"

        refresh_secret =
          if scenario == :invalid
            supplied_secret
          else
            root = klass.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
            root.update!(authentication_context: "normal") if root.is_a?(OperatorToken)
            root.rotate_refresh_token!
          end
        install_browser_cookie(AuthenticationCookieName.refresh, refresh_secret, host)
        install_browser_cookie(AuthenticationCookieName.access, "stale-access-cookie", host)
        install_browser_cookie(AuthenticationCookieName.dbsc, "stale-dbsc-cookie", host)

        if scenario == :expired
          travel_to(root.discard_at + 1.second) do
            post public_send(refresh_route), as: :json
          end
        else
          post public_send(refresh_route), as: :json
        end

        assert_response :unauthorized
        assert_nil session[:refresh_boundary_marker]
        assert_predicate cookies[AuthenticationCookieName.access], :blank?
        assert_predicate cookies[AuthenticationCookieName.refresh], :blank?
        assert_predicate cookies[AuthenticationCookieName.dbsc], :blank?
      end
    end
  end

  test "risk-stopped App and Org roots clear OP cookies and the Rails session" do
    [
      [ClientToken, "PRIVATE_VISA_SERVICE_URL", :visa_app_edge_v0_token_refresh_path,
       :user_token_binding_method_id, ClientTokenBindingMethod::DBSC,
       :user_token_dbsc_status_id, ClientTokenDbscStatus::ACTIVE,],
      [OperatorToken, "PRIVATE_VISA_STAFF_URL", :visa_org_edge_v0_token_refresh_path,
       :staff_token_binding_method_id, OperatorTokenBindingMethod::DBSC,
       :staff_token_dbsc_status_id, OperatorTokenDbscStatus::ACTIVE,],
    ].each do |klass, host_key, refresh_route, binding_key, binding, status_key, status|
      host = ENV.fetch(host_key)
      host! host
      root = klass.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if root.is_a?(OperatorToken)
      root.update!(
        binding_key => binding,
        status_key => status,
        :dbsc_session_id => SecureRandom.uuid,
      )
      root.device_session_record.update!(dbsc_bound_at: Time.current)
      get "/"
      session[:refresh_boundary_marker] = "preexisting"
      install_browser_cookie(AuthenticationCookieName.access, "stale-access-cookie", host)
      install_browser_cookie(AuthenticationCookieName.refresh, root.rotate_refresh_token!, host)
      install_browser_cookie(AuthenticationCookieName.dbsc, "unbound-browser-secret", host)

      post public_send(refresh_route), as: :json

      assert_response :unauthorized
      assert_predicate root.reload, :revoked?
      assert_nil session[:refresh_boundary_marker]
      assert_predicate cookies[AuthenticationCookieName.access], :blank?
      assert_predicate cookies[AuthenticationCookieName.refresh], :blank?
      assert_predicate cookies[AuthenticationCookieName.dbsc], :blank?
    end
  end

  private

  def attempt_unbound_registration(controller, route, challenge, host, scenario)
    original = controller.allow_forgery_protection
    controller.allow_forgery_protection = true
    key = OpenSSL::PKey::EC.generate("prime256v1")
    nonce = (scenario == :invalid) ? SecureRandom.hex(16) : challenge.challenge
    audience = "https://#{host}#{route}"
    proof = JWT.encode(
      { "jti" => nonce, "aud" => audience, "iat" => Time.current.to_i },
      key, "ES256", { "typ" => "dbsc+jwt", "jwk" => JWT::JWK.new(key).export },
    )
    post(
      route, headers: {
        "Origin" => "https://#{host}",
        "Sec-Fetch-Site" => (scenario == :cross_site) ? "cross-site" : "same-origin",
        "Secure-Session-Response" => DbscHeaderSerializer.string(proof),
      }, as: :json,
    )

    assert_response((scenario == :cross_site) ? :forbidden : :unprocessable_content)
    assert_not response.cookies.key?(AuthenticationCookieName.dbsc)
  ensure
    controller.allow_forgery_protection = original
  end

  def install_browser_cookie(name, value, host)
    cookies << Rack::Test::Cookie.new("#{name}=#{Rack::Utils.escape(value)}", URI.parse("https://#{host}/"))
  end
end
