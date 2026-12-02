# frozen_string_literal: true

# Exact localized refusal text is part of the public contract.
# rubocop:disable I18n/RailsI18n/DecorateString

require "test_helper"

class OidcCurrentDeviceLogoutTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  CASES = {
    "app" => {
      token: ClientToken,
      grant: OpAppGrant,
      hint: OpAppGrantLogoutHint,
      stop: OpAppAuthorityStop,
      participant: OpAppAuthorityStopParticipant,
      target: OpAppAuthorityStopRootTarget,
      owner: :subject_public_id,
      device: ClientDeviceSession,
      root: :client_token_id,
      kind: :user_token_kind_id,
      kind_value: ClientTokenKind::BROWSER_WEB,
      resource_type: "client",
      visa_host: :visa_service,
    },
    "org" => {
      token: OperatorToken,
      grant: OpOrgGrant,
      hint: OpOrgGrantLogoutHint,
      stop: OpOrgAuthorityStop,
      participant: OpOrgAuthorityStopParticipant,
      target: OpOrgAuthorityStopRootTarget,
      owner: :subject_public_id,
      device: OperatorDeviceSession,
      root: :operator_token_id,
      kind: :staff_token_kind_id,
      kind_value: OperatorTokenKind::BROWSER_WEB,
      resource_type: "operator",
      visa_host: :visa_staff,
    },
  }.freeze

  test "Base APP hinted logout refreshes a missing access cookie only at confirmation" do
    root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
    device = root.device_session_record
    client = OidcClientRegistry.find!("base-app-ww")
    grant = OpAppGrant.create!(
      client_token_id: root.id, device_session_id: device.id, authentication_epoch: root.authentication_epoch,
      oidc_client_id: client.client_id, oidc_scope: "openid", oidc_jti: SecureRandom.uuid,
      oidc_nonce: SecureRandom.hex(16), oidc_auth_time: 1.minute.ago,
      refresh_token_expires_at: 10.minutes.from_now,
    )
    hint = OidcIdTokenIssuer.call(
      resource_type: "client", client:, nonce: grant.oidc_nonce, issuer: OidcIssuer.for_resource_type("client"),
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"), subject: root.subject_public_id,
      sid: grant.public_id, auth_time: grant.oidc_auth_time, acr: "aal1", amr: ["pwd"],
    )
    host = Rails.configuration.x.boot_config.fetch(:hosts).visa_service.host
    https!
    host! host
    refresh = root.rotate_refresh_token!
    cookies[AuthenticationCookieName.refresh] = refresh

    assert_nil cookies[AuthenticationCookieName.access]
    state = SecureRandom.urlsafe_base64(32)
    get visa_app_oidc_logout_path, params: {
      client_id: client.client_id,
      id_token_hint: hint,
      state:,
      post_logout_redirect_uri: client.post_logout_redirect_uris.first,
      ri: "jp",
    }

    assert_response :ok
    assert_select "form[action*='/oidc/logout/confirmation']"
    assert_equal root.id, device.reload.current_refresh_token_id
    assert_nil root.reload.rotated_at
    assert_nil response.cookies[AuthenticationCookieName.access]
    assert_nil response.cookies[AuthenticationCookieName.refresh]
    assert_predicate device, :usable?

    post visa_app_oidc_logout_confirmation_path(ri: "jp")

    replacement = ClientToken.find(device.reload.current_refresh_token_id)

    assert_not_equal root.id, replacement.id
    assert_predicate root.reload.rotated_at, :present?
    assert_equal root.id, grant.reload.client_token_id
    digest = OidcLogoutOperation.evidence_ref(realm: "app", client_id: client.client_id, sid: grant.public_id, state:)
    operation = ClientOidcLogoutOperation.find_by!(operation_digest: digest.delete_prefix("oidc_logout:"))

    assert_equal replacement.public_id, operation.root_public_id
    assert_equal "stopped", operation.outcome
    assert_predicate replacement, :revoked?
  end

  [true, false].each do |hinted|
    test "App cross-site logout stages the request without a root and stops only on POST (hinted: #{hinted})" do
      root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
      client = OidcClientRegistry.find!("core-app-jp")
      browser = app_logout_browser
      fields = app_logout_return_fields(client)
      fields[:id_token_hint] = app_logout_hint(root, client) if hinted
      stops = OpAppAuthorityStop.count

      browser.get("/oidc/logout", params: fields, headers: app_cross_site_navigation_headers)

      assert_equal 200, browser.response.status
      assert_includes browser.response.body, "/oidc/logout/confirmation"
      pending = browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY].deep_dup

      assert_equal(hinted ? "id_token_hint" : "no_hint", pending.fetch("source"))
      assert_nil pending["root_public_id"]
      assert_nil pending["device_session_public_id"]
      if hinted
        assert_predicate pending["hint_sid"], :present?
        assert_equal root.subject_public_id, pending.fetch("hint_sub")
        assert_not_includes pending.values, fields.fetch(:id_token_hint)
      end
      browser.get("/oidc/logout", params: fields, headers: app_cross_site_navigation_headers)

      assert_equal 200, browser.response.status
      assert_equal pending, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      retry_fields = fields.merge(state: "different-request")
      browser.get(
        "/oidc/logout",
        params: retry_fields,
        headers: app_cross_site_navigation_headers.merge("Sec-Fetch-Dest" => "iframe"),
      )

      assert_equal 403, browser.response.status
      assert_equal pending, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]

      browser.get("/oidc/logout", params: retry_fields, headers: app_cross_site_navigation_headers)

      assert_equal 200, browser.response.status
      replacement = browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      nonce = Nokogiri::HTML(browser.response.body).at_css("input[name=logout_confirmation_nonce]")["value"]

      assert_equal retry_fields.fetch(:state), replacement.fetch("state")
      assert_nil replacement["root_public_id"]
      assert_equal stops, OpAppAuthorityStop.count
      assert_not_predicate root.reload, :revoked?
      assert_app_logout_auth_cookies_untouched(browser)

      browser.cookies << app_logout_access_cookie(root)
      browser.post("/oidc/logout/confirmation?ri=jp")

      assert_equal 403, browser.response.status
      assert_not_predicate root.reload, :revoked?
      assert_equal stops, OpAppAuthorityStop.count

      browser.post("/oidc/logout/confirmation?ri=jp", params: { logout_confirmation_nonce: nonce })

      assert_predicate root.reload, :revoked?
      assert_equal stops + 1, OpAppAuthorityStop.count
      assert_app_logout_return(browser, retry_fields)
    end
  end

  test "App no-hint confirmation returns state without stopping authority when signed out" do
    browser = app_logout_browser
    fields = app_logout_return_fields(OidcClientRegistry.find!("core-app-jp"))
    stops = OpAppAuthorityStop.count

    browser.get("/oidc/logout", params: fields, headers: app_cross_site_navigation_headers)

    assert_equal 200, browser.response.status
    browser.post("/oidc/logout/confirmation?ri=jp")

    assert_equal stops, OpAppAuthorityStop.count
    assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
    assert_app_logout_auth_cookies_untouched(browser)
    assert_app_logout_return(browser, fields)
  end

  test "App returns directly to the registered external conformance RP without an OP session" do
    previous_alias = ENV["OIDC_CONFORMANCE_SUITE_ALIAS"]
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "umaxica-visa-app"
    browser = open_session
    browser.host!(Rails.configuration.x.boot_config.fetch(:hosts).visa_service.host)
    browser.https!
    target = "https://www.certification.openid.net/test/a/umaxica-visa-app/post_logout_redirect"
    stops = OpAppAuthorityStop.count

    browser.get(
      "/oidc/logout",
      params: { client_id: "oidf-conformance-1", post_logout_redirect_uri: target, state: "suite-state", ri: "jp" },
    )

    assert_equal 200, browser.response.status
    browser.post("/oidc/logout/confirmation?ri=jp")

    assert_equal 303, browser.response.status
    assert_equal "#{target}?state=suite-state", browser.response.location
    assert_equal stops, OpAppAuthorityStop.count
  ensure
    if previous_alias.nil?
      ENV.delete("OIDC_CONFORMANCE_SUITE_ALIAS")
    else
      ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = previous_alias
    end
  end

  CASES.each do |realm, config|
    test "#{realm} status returns only the matching live logout decision" do
      client_id = "base-#{realm}-ww"
      sid = PublicId.generate
      state = SecureRandom.urlsafe_base64(32)
      digest = OidcLogoutOperation.evidence_ref(realm:, client_id:, sid:, state:).delete_prefix("oidc_logout:")
      model = (realm == "app") ? ClientOidcLogoutOperation : OperatorOidcLogoutOperation
      operation = model.create!(
        operation_digest: digest, root_public_id: PublicId.generate, outcome: "cancelled",
        expires_at: 1.minute.from_now,
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      fields = { client_id:, sid:, state: }

      other_realm = (realm == "app") ? "org" : "app"
      RuntimeRole.stub(:current, "op-base-#{other_realm}") do
        browser.post("/oidc/session_status", params: fields)

        assert_equal 404, browser.response.status
      end
      RuntimeRole.stub(:current, "op-base-#{realm}") do
        browser.post("/oidc/session_status", params: fields)

        assert_equal 401, browser.response.status
      end
      endpoint = "#{OidcIssuer.for_resource_type(config.fetch(:resource_type))}/oidc/session_status"
      signed_fields =
        lambda do |request_state|
          assertion = OidcClientAssertionJwt.issue(client_id:, token_url: endpoint)

          assert_predicate assertion, :present?
          fields.merge(
            state: request_state, client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
            client_assertion: assertion,
          )
        end
      signed = signed_fields.call(state)
      RuntimeRole.stub(:current, "op-base-#{realm}") do
        browser.post("/oidc/session_status", params: signed)
      end

      assert_equal 200, browser.response.status
      assert_equal({ "active" => false, "outcome" => "cancelled" }, browser.response.parsed_body)

      browser.post("/oidc/session_status", params: signed)

      assert_equal 401, browser.response.status
      browser.post("/oidc/session_status", params: signed_fields.call(SecureRandom.urlsafe_base64(32)))

      assert_equal "unknown", browser.response.parsed_body.fetch("outcome")

      config.fetch(:grant).connection_class_for_self.stub(:database_writer_available?, false) do
        browser.post("/oidc/session_status", params: signed_fields.call(state))
      end

      assert_equal 503, browser.response.status
      assert_empty browser.response.body

      operation.update!(expires_at: 1.second.ago)
      browser.post("/oidc/session_status", params: signed_fields.call(state))

      assert_equal "unknown", browser.response.parsed_body.fetch("outcome")
    end

    test "#{realm} commits Base cancel and stop decisions on the real Visa routes" do
      actor = (realm == "app") ? "logout-1001" : "logout-1002"
      device = config.fetch(:device).create!(subject_public_id: actor)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value), :device_session => device,
      )
      client = OidcClientRegistry.find!("base-#{realm}-ww")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => root.id, :device_session_id => device.id,
        :oidc_client_id => client.client_id, :oidc_scope => "openid", :oidc_jti => SecureRandom.uuid,
        :oidc_nonce => SecureRandom.hex(16), :oidc_auth_time => 1.minute.ago,
        :refresh_token_expires_at => 1.minute.from_now,
      )
      type = config.fetch(:resource_type)
      issuer_id = OidcIssuer.jwt_issuer_id_for_resource_type(type)
      hint = OidcIdTokenIssuer.call(
        resource_type: type, client:, nonce: grant.oidc_nonce, issuer: OidcIssuer.for_resource_type(type),
        jwt_issuer_id: issuer_id, subject: actor, sid: grant.public_id, auth_time: grant.oidc_auth_time,
        acr: "aal1", amr: ["pwd"],
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      grant_class = config.fetch(:grant)
      status_endpoint = "#{OidcIssuer.for_resource_type(type)}/oidc/session_status"
      status_fields = {
        client_id: client.client_id,
        sid: grant.public_id,
        client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
        client_assertion: OidcClientAssertionJwt.issue(client_id: client.client_id, token_url: status_endpoint),
      }
      grant_class.stub(:database_now, grant.refresh_token_expires_at - 45.seconds) do
        browser.post("/oidc/session_status", params: status_fields)
      end

      assert_equal 200, browser.response.status
      assert_equal({ "active" => true, "expires_in" => 45 }, browser.response.parsed_body)

      claims = AuthorizationTokenClaims.build(
        resource: nil, subject: actor, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: device.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        claims, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE, issuer_id:,
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      operation_model = (realm == "app") ? ClientOidcLogoutOperation : OperatorOidcLogoutOperation

      %w(cancelled stopped).each do |outcome|
        state = SecureRandom.urlsafe_base64(32)
        browser.get(
          "/oidc/logout", params: {
            id_token_hint: hint,
            client_id: client.client_id,
            state:,
            post_logout_redirect_uri: client.post_logout_redirect_uris.first,
            ri: "jp",
          },
        )

        assert_equal 303, browser.response.status
        digest = OidcLogoutOperation.evidence_ref(
          realm:, client_id: client.client_id, sid: grant.public_id, state:,
        ).delete_prefix("oidc_logout:")
        operation = operation_model.find_by!(operation_digest: digest)

        assert_equal "pending", operation.outcome
        fields = (outcome == "cancelled") ? { decision: "cancel" } : {}
        if outcome == "cancelled"
          browser.post("/oidc/logout/confirmation?ri=jp", params: fields)
        else
          participant = nil
          polls = 0
          dispatch_in_another_worker =
            lambda do |**dispatch|
              assert_equal realm, dispatch.fetch(:realm)
              participant = config.fetch(:participant).find_by!(stop_id: dispatch.fetch(:stop_id))

              assert participant.claim_delivery!(lease_seconds: 30)
            end
          finish_other_attempt =
            lambda do |_interval|
              polls += 1
              if polls == 3
                assert_equal :acknowledged, participant.record_delivery_result!(outcome: :acknowledged)
              end
            end
          OpOutboxDispatchJob.stub(:perform_now, dispatch_in_another_worker) do
            Kernel.stub(:sleep, finish_other_attempt) do
              browser.post("/oidc/logout/confirmation?ri=jp", params: fields)
            end
          end

          assert_equal 3, polls
          assert_equal 1, participant.reload.delivery_attempts
        end

        assert_equal 303, browser.response.status
        assert_equal "#{client.post_logout_redirect_uris.first}&state=#{state}", browser.response.location
        assert_equal outcome, operation.reload.outcome
        assert_equal outcome == "stopped", root.reload.revoked?
        assert_equal outcome == "stopped", grant.reload.revoked?
      end
    end

    test "#{realm} refuses authorization without PAR without revoking an existing device session" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      before = config.fetch(:stop).count
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      browser.get(
        "/oauth/authorize",
        params: {
          client_id: client.client_id,
          code_challenge: "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
          code_challenge_method: "S256",
          nonce: "existing-device-session-nonce",
          redirect_uri: client.redirect_uris_by_realm.fetch(config.fetch(:resource_type)).first,
          response_type: "code",
          ri: "jp",
          scope: "openid profile",
          state: "existing-device-session-state",
        },
      )

      assert_equal 400, browser.response.status
      assert_nil browser.response.location
      assert_equal before, config.fetch(:stop).count
      assert_not_predicate root.reload, :revoked?
      assert_predicate root.device_session.reload, :usable?
    end

    test "#{realm} logout confirmation posts to its separate confirmation endpoint" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      [nil, "jp"].each do |region|
        host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
        browser = open_session
        browser.host!(host)
        browser.https!
        type = config.fetch(:resource_type)
        payload = AuthorizationTokenClaims.build(
          resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
          access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
          oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
        )
        credential = JitSecurityJwtKeyring.encode(
          payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                   issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
        )
        browser.cookies << Rack::Test::Cookie.new(
          "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
        )
        browser.get("/oidc/logout", params: region ? { ri: region } : {})
        if region.nil?
          assert_equal 302, browser.response.status
          redirected = URI.parse(browser.response.location)
          region = Rack::Utils.parse_nested_query(redirected.query).fetch("ri")
          browser.get(redirected.request_uri)
        end

        assert_equal 200, browser.response.status
        assert_equal "strict-origin", browser.response.headers["Referrer-Policy"]
        assert_includes browser.response.headers.fetch("Cache-Control"), "no-store"
        document = Nokogiri::HTML(browser.response.body)

        assert_nil document.at_css("script[data-page]"), "Visa logout confirmation must be server-rendered ERB"
        form = document.at_css("form[method='post']")

        assert form
        assert_equal "/oidc/logout/confirmation?#{{ ri: region }.to_query}", form["action"]
        assert_nil form["data-turbo"]
        assert_equal({ "ri" => region }, Rack::Utils.parse_nested_query(URI.parse(form["action"]).query))
        assert_nil document.at_css("main a"), "Visa logout confirmation must not render a home link"
        # The confirmation redirects directly to the RP's post-logout URI; browsers apply
        # form-action to that redirect, so every registered post-logout origin of this realm is
        # allowed here.
        form_action = browser.response.headers.fetch("Content-Security-Policy").split(";").map(&:strip)
          .find { |directive| directive.start_with?("form-action ") }.split(/\s+/).drop(1)
        post_logout_origins =
          OidcClientRegistry.client_ids.flat_map do |client_id|
            client = OidcClientRegistry.find!(client_id)
            next [] unless client.redirect_uris_by_realm.key?(config.fetch(:resource_type))

            client.post_logout_redirect_uris.map do |uri|
              parsed = URI.parse(uri)
              port = (parsed.port == parsed.default_port) ? "" : ":#{parsed.port}"
              "#{parsed.scheme}://#{parsed.host}#{port}"
            end
          end

        assert_predicate post_logout_origins, :present?
        post_logout_origins.each { |origin| assert_includes form_action, origin }
        browser.get("/oidc/logout", params: { ri: region })

        assert_equal 200, browser.response.status
        assert_equal "strict-origin", browser.response.headers["Referrer-Policy"]
      end
    end

    test "#{realm} validates hint signature issuer audience and accepts an expired hint" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => root.id, :device_session_id => root.device_session_id,
        :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: root.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      client = OidcClientRegistry.find!(grant.oidc_client_id)
      foreign = OidcIdTokenIssuer.call(
        resource_type: config.fetch(:resource_type), client: client, nonce: "nonce", issuer: "https://foreign.example",
        jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(config.fetch(:resource_type)),
        subject: root.subject_public_id,
        sid: grant.public_id, auth_time: Time.current, acr: "aal1", amr: ["pwd"],
      )
      invalids = [
        ["#{config.fetch(:hint).find_by!(grant_id: grant.id).id_token}x", client.client_id],
        [foreign, client.client_id],
        [config.fetch(:hint).find_by!(grant_id: grant.id).id_token, "warp-#{realm}-jp"],
      ]
      invalids.each do |token, client_id|
        host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
        browser = open_session
        browser.host!(host)
        browser.https!
        type = config.fetch(:resource_type)
        payload = AuthorizationTokenClaims.build(
          resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
          access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
          oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
        )
        credential = JitSecurityJwtKeyring.encode(
          payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                   issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
        )
        browser.cookies << Rack::Test::Cookie.new(
          "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
        )
        client = OidcClientRegistry.find!(grant.oidc_client_id)
        browser.get(
          "/oidc/logout", params: {
            id_token_hint: token,
            client_id: client_id,
            post_logout_redirect_uri: client.post_logout_redirect_uris.first,
            state: "test-state",
            ri: "jp",
            lx: "en",
          },
        )

        assert_equal 400, browser.response.status
        assert_nil browser.response.location
        assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
        assert_not_includes browser.response.body, I18n.t("sign.shared.sign_out.completed_description", locale: :en)
        assert_not_predicate root.reload, :revoked?
        assert_predicate grant.reload, :active?
      end

      expired = OidcIdTokenIssuer.call(
        resource_type: config.fetch(:resource_type), client: client, nonce: "nonce",
        issued_at: 10.minutes.ago, expires_at: 1.minute.ago,
        issuer: OidcIssuer.for_resource_type(config.fetch(:resource_type)),
        jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(config.fetch(:resource_type)),
        subject: root.subject_public_id,
        sid: grant.public_id, auth_time: 11.minutes.ago, acr: "aal1", amr: ["pwd"],
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      client = OidcClientRegistry.find!(grant.oidc_client_id)
      browser.get(
        "/oidc/logout", params: {
          id_token_hint: expired,
          client_id: grant.oidc_client_id,
          post_logout_redirect_uri: client.post_logout_redirect_uris.first,
          state: "test-state",
          ri: "jp",
          lx: "en",
        },
      )

      assert_equal 303, browser.response.status
      pending = browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]

      assert_equal root.device_session.public_id, pending.fetch("device_session_public_id")
      assert_equal grant.public_id, pending.fetch("grant_public_id")
      assert_not_predicate root.reload, :revoked?
      assert_predicate grant.reload, :active?
    end

    test "#{realm} invalid hint displays a localized public error" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => root.id, :device_session_id => root.device_session_id,
        :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: root.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      %w(en ja).each do |locale|
        host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
        browser = open_session
        browser.host!(host)
        browser.https!
        type = config.fetch(:resource_type)
        payload = AuthorizationTokenClaims.build(
          resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
          access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
          oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
        )
        credential = JitSecurityJwtKeyring.encode(
          payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                   issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
        )
        browser.cookies << Rack::Test::Cookie.new(
          "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
        )
        client = OidcClientRegistry.find!(grant.oidc_client_id)
        browser.get(
          "/oidc/logout", params: {
            id_token_hint: "invalid-hint",
            client_id: grant.oidc_client_id,
            post_logout_redirect_uri: client.post_logout_redirect_uris.first,
            state: "test-state",
            ri: "jp",
            lx: locale,
          },
        )

        assert_equal 400, browser.response.status
        assert_equal I18n.t("sign.shared.sign_out.invalid_request", locale: locale), browser.response.body
        assert_not_predicate root.reload, :revoked?
        assert_predicate grant.reload, :active?
      end
    end

    test "#{realm} invalid hint preserves the protocol error in JSON" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get(
        "/oidc/logout", params: { id_token_hint: "invalid-hint", ri: "jp" },
                        headers: { "Accept" => "application/json" },
      )

      assert_equal 400, browser.response.status
      assert_equal "no-referrer", browser.response.headers["Referrer-Policy"]
      assert_equal "invalid_request", browser.response.parsed_body.fetch("error")
      assert_equal "id_token_hint is invalid", browser.response.parsed_body.fetch("error_description")
      assert_not_predicate root.reload, :revoked?
    end

    test "#{realm} an unregistered return URI is refused even without a hint" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get(
        "/oidc/logout", params: {
          client_id: "core-#{realm}-jp", post_logout_redirect_uri: "https://attacker.example/return", ri: "jp",
        },
      )

      assert_equal 400, browser.response.status
      assert_nil browser.response.location
      assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      assert_not_predicate root.reload, :revoked?
    end

    test "#{realm} retry after an unknown uncommitted stop ends the same device" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      AuthenticationLogoutCurrentSession.stub(:new, ->(**) { UncommittedUnknown.new }) do
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 503, browser.response.status
      assert_not_predicate root.reload, :revoked?
      assert_predicate browser.cookies[AuthenticationCookieName.access], :present?
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 303, browser.response.status
      assert_predicate root.reload, :revoked?
    end

    test "#{realm} a different logout request cannot reuse another tab's pending return state" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      first_client = OidcClientRegistry.find!("core-#{realm}-jp")
      second_client = OidcClientRegistry.find!("warp-#{realm}-jp")
      first_uri = first_client.post_logout_redirect_uris.first
      second_uri = second_client.post_logout_redirect_uris.first

      assert_not_equal first_uri, second_uri

      browser.get(
        "/oidc/logout", params: {
          client_id: first_client.client_id,
          post_logout_redirect_uri: first_uri,
          state: "first-tab-state",
          ri: "jp",
        },
      )

      assert_equal 303, browser.response.status
      original_pending = browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY].deep_dup
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_equal original_pending, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      stop_count = config.fetch(:stop).count
      browser.get(
        "/oidc/logout", params: {
          client_id: first_client.client_id,
          post_logout_redirect_uri: first_uri,
          state: "first-tab-state",
          ri: "jp",
        },
      )

      assert_equal 200, browser.response.status
      assert_equal original_pending, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      browser.get(
        "/oidc/logout", params: {
          client_id: first_client.client_id,
          post_logout_redirect_uri: first_uri,
          state: "changed-state",
          ri: "jp",
        },
      )

      if realm == "app"
        assert_equal 303, browser.response.status
        browser.follow_redirect!

        assert_equal 200, browser.response.status
        assert_equal "changed-state",
                     browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY].fetch("state")
      else
        assert_equal 403, browser.response.status
        assert_nil browser.response.location
        assert_equal original_pending, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      end
      current_pending = browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY].deep_dup
      browser.get(
        "/oidc/logout", params: {
          client_id: second_client.client_id,
          post_logout_redirect_uri: second_uri,
          state: "second-tab-state",
          ri: "jp",
        },
      )

      assert_equal 403, browser.response.status
      assert_nil browser.response.location
      assert_equal current_pending, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      assert_equal stop_count, config.fetch(:stop).count
      assert_not_predicate root.reload, :revoked?
      assert_predicate root.device_session.reload, :usable?
    end

    test "#{realm} a new pending request supersedes the previous completion marker" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      old_root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      new_root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: old_root.device_session.public_id,
        oidc_jti: old_root.oidc_jti, authentication_context: old_root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 303, browser.response.status
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: new_root.device_session.public_id,
        oidc_jti: new_root.oidc_jti, authentication_context: new_root.strict_authentication_context_value.to_s,
      )
      cookie = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(cookie)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      travel 5.minutes
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 422, browser.response.status
      assert_predicate new_root.reload, :currently_usable?
    end

    test "#{realm} an old confirmation after a new sign-in cannot end the new device" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      old_root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      new_root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: old_root.device_session.public_id,
        oidc_jti: old_root.oidc_jti, authentication_context: old_root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 303, browser.response.status
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: new_root.device_session.public_id,
        oidc_jti: new_root.oidc_jti, authentication_context: new_root.strict_authentication_context_value.to_s,
      )
      new_cookie = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(new_cookie)}", URI.parse("https://#{host}/"),
      )
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 422, browser.response.status
      assert_predicate new_root.reload, :currently_usable?
    end

    test "#{realm} verified hint without an OP session is refused at the realm authorization boundary" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => root.id, :device_session_id => root.device_session_id,
        :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: root.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!

      { "en" => "This action is not allowed.", "ja" => "禁止された振る舞いです" }.each do |locale, message|
        client = OidcClientRegistry.find!(grant.oidc_client_id)
        entry_logs = []
        collect_entry_log =
          ->(line = nil, &) {
            entry_logs << line if line.to_s.include?("oidc.logout.entry_refused")
          }
        Rails.logger.stub(:info, collect_entry_log) do
          browser.get(
            "/oidc/logout", params: {
              id_token_hint: config.fetch(:hint).find_by!(grant_id: grant.id).id_token,
              client_id: grant.oidc_client_id,
              post_logout_redirect_uri: client.post_logout_redirect_uris.first,
              state: "test-state",
              ri: "jp",
              lx: locale,
            },
          )
        end

        expected_log = JitLogEvent.format("oidc.logout.entry_refused", realm:, reason: :missing_access_token)

        if realm == "app"
          assert_equal 200, browser.response.status
          assert_empty entry_logs
          browser.post("/oidc/logout/confirmation?ri=jp&lx=#{locale}")
        else
          assert_equal [expected_log], entry_logs
        end

        assert_equal 403, browser.response.status
        assert_equal message, browser.response.body
        assert_nil browser.response.location
        assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
        assert_not_predicate root.reload, :revoked?
        assert_predicate grant.reload, :active?
      end
    end

    test "#{realm} a hint for another device of the same person cannot select its grant" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      current = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      other = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => other.id,
        :device_session_id => other.device_session_id, :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: other.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: current.device_session.public_id,
        oidc_jti: current.oidc_jti, authentication_context: current.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      cookie = Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.cookies << cookie if realm == "org"
      client = OidcClientRegistry.find!(grant.oidc_client_id)
      browser.get(
        "/oidc/logout", params: {
          id_token_hint: config.fetch(:hint).find_by!(grant_id: grant.id).id_token,
          client_id: grant.oidc_client_id,
          post_logout_redirect_uri: client.post_logout_redirect_uris.first,
          state: "test-state",
          ri: "jp",
          lx: "en",
        },
      )

      if realm == "app"
        assert_equal 200, browser.response.status
        assert_not_predicate current.reload, :revoked?
        assert_not_predicate other.reload, :revoked?
        browser.cookies << cookie
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 403, browser.response.status
      assert_equal "This action is not allowed.", browser.response.body
      assert_nil browser.response.location
      assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      assert_not_predicate current.reload, :revoked?
      assert_not_predicate other.reload, :revoked?
      assert_predicate grant.reload, :active?
    end

    test "#{realm} a hint for an unrelated person cannot select its grant" do
      current_actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      other_actor = "logout-#{9_000_000 + SecureRandom.random_number(1_000_000)}"
      current = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => current_actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: current_actor,
        ),
      )
      other = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => other_actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: other_actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => other.id,
        :device_session_id => other.device_session_id, :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: other.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: current_actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: current.device_session.public_id,
        oidc_jti: current.oidc_jti, authentication_context: current.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      cookie = Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.cookies << cookie if realm == "org"
      client = OidcClientRegistry.find!(grant.oidc_client_id)
      browser.get(
        "/oidc/logout", params: {
          id_token_hint: config.fetch(:hint).find_by!(grant_id: grant.id).id_token,
          client_id: grant.oidc_client_id,
          post_logout_redirect_uri: client.post_logout_redirect_uris.first,
          state: "test-state",
          ri: "jp",
          lx: "en",
        },
      )

      if realm == "app"
        assert_equal 200, browser.response.status
        assert_not_predicate current.reload, :revoked?
        assert_not_predicate other.reload, :revoked?
        browser.cookies << cookie
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 403, browser.response.status
      assert_equal "This action is not allowed.", browser.response.body
      assert_nil browser.response.location
      assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      assert_not_predicate current.reload, :revoked?
      assert_not_predicate other.reload, :revoked?
      assert_predicate grant.reload, :active?
    end

    test "#{realm} a no-hint request without an OP session follows the realm confirmation policy" do
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      before = config.fetch(:stop).count
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      if realm == "app"
        assert_equal 200, browser.response.status
        assert_equal "text/html", browser.response.media_type
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

        assert_equal 200, browser.response.status
        assert_equal I18n.t("sign.shared.sign_out.already_signed_out", locale: :en), browser.response.body
      else
        assert_equal 403, browser.response.status
      end

      assert_equal "text/plain", browser.response.media_type
      assert_includes browser.response.headers["Cache-Control"], "no-store"

      assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      assert_equal before, config.fetch(:stop).count
    end

    [false, true].each do |same_device|
      test "#{realm} confirmation refuses a replacement root (same device: #{same_device})" do
        actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
        original = config.fetch(:token).create!(
          :authentication_epoch => 0, config.fetch(:owner) => actor,
          config.fetch(:kind) => config.fetch(:kind_value),
          :device_session => config.fetch(:device).create!(
            subject_public_id: actor,
          ),
        )
        host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
        browser = open_session
        browser.host!(host)
        browser.https!
        type = config.fetch(:resource_type)
        payload = AuthorizationTokenClaims.build(
          resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
          access_token_ttl: 60.seconds, session_public_id: original.device_session.public_id,
          oidc_jti: original.oidc_jti, authentication_context: original.strict_authentication_context_value.to_s,
        )
        credential = JitSecurityJwtKeyring.encode(
          payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                   issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
        )
        browser.cookies << Rack::Test::Cookie.new(
          "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
        )
        browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

        assert_equal 200, browser.response.status
        assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
        replacement =
          if same_device
            original.rotate_refresh_token!
            refresh_digest = original.reload.refresh_token_digest
            rotation = config.fetch(:token).rotate_refresh!(presented_refresh_digest: refresh_digest)

            assert_equal :rotated, rotation.fetch(:status)
            token = rotation.fetch(:token)

            assert_equal original.device_session_id, token.device_session_id
            token
          else
            config.fetch(:token).create!(
              :authentication_epoch => 0, config.fetch(:owner) => actor,
              config.fetch(:kind) => config.fetch(:kind_value),
              :device_session => config.fetch(:device).create!(
                subject_public_id: actor,
              ),
            )
          end
        host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
        type = config.fetch(:resource_type)
        payload = AuthorizationTokenClaims.build(
          resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
          access_token_ttl: 60.seconds, session_public_id: replacement.device_session.public_id,
          oidc_jti: replacement.oidc_jti, authentication_context: replacement.strict_authentication_context_value.to_s,
        )
        cookie = JitSecurityJwtKeyring.encode(
          payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                   issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
        )
        browser.cookies << Rack::Test::Cookie.new(
          "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(cookie)}", URI.parse("https://#{host}/"),
        )
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

        assert_equal 403, browser.response.status
        assert_equal "This action is not allowed.", browser.response.body
        assert_not_predicate original.reload, :revoked?
        assert_not_predicate replacement.reload, :revoked?
      end
    end

    test "#{realm} a repeated confirmation reports already signed out and writes no second stop" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 303, browser.response.status
      stops = config.fetch(:stop).count
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 200, browser.response.status
      assert_equal "text/plain", browser.response.media_type
      assert_equal "You are already signed out.", browser.response.body

      assert_equal stops, config.fetch(:stop).count
    end

    test "#{realm} programming errors during the stop propagate" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      failure = ->(**) { raise NoMethodError, "broken stop implementation" }

      OpAuthorityStopCommitter.stub(:stop_root, failure) do
        assert_raises(NoMethodError) { browser.post("/oidc/logout/confirmation?ri=jp&lx=en") }
      end

      assert_not_predicate root.reload, :revoked?
    end

    test "#{realm} a failed precondition on an active device is forbidden" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      failure = ->(**) { raise AuthenticationLogoutCurrentSession::PreconditionFailed, "changed" }
      OpAuthorityStopCommitter.stub(:stop_root, failure) do
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 403, browser.response.status
      assert_not_predicate root.reload, :revoked?
      assert_predicate browser.cookies[AuthenticationCookieName.access], :present?
    end

    test "#{realm} a failed precondition after a committed stop reports already signed out" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      original_new = AuthenticationLogoutCurrentSession.method(:new)
      factory = ->(**arguments) { CommittedPrecondition.new(original_new.call(**arguments)) }
      AuthenticationLogoutCurrentSession.stub(:new, factory) do
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 200, browser.response.status
      assert_equal "text/plain", browser.response.media_type
      assert_equal "You are already signed out.", browser.response.body

      assert_predicate root.reload, :revoked?
      assert_not browser.cookies[AuthenticationCookieName.access].present?
    end

    test "#{realm} an unreadable persisted root preserves the browser and returns unknown" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      root_class = root.class
      original_find = root_class.method(:find_by)
      stop_failed = false
      lookup =
        lambda do |**attributes|
          raise ActiveRecord::ConnectionNotEstablished,
                "writer unavailable" if stop_failed && attributes.key?(:public_id)

          original_find.call(**attributes)
        end
      failure =
        lambda do |**|
          stop_failed = true
          raise ActiveRecord::StatementInvalid, "stop failed"
        end
      root_class.stub(:find_by, lookup) do
        OpAuthorityStopCommitter.stub(:stop_root, failure) do
          browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
        end
      end

      assert_equal 503, browser.response.status
      if realm == "app"
        assert_equal "text/plain", browser.response.media_type
        assert_equal I18n.t("sign.shared.sign_out.indeterminate_description", locale: :en), browser.response.body
      end

      assert_nil browser.response.location
      assert_not_predicate root.reload, :revoked?
      assert_predicate browser.cookies[AuthenticationCookieName.access], :present?
    end

    test "#{realm} a stop failing before commit keeps the browser and pending request" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => root.id, :device_session_id => root.device_session_id,
        :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: root.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      failure = ->(**) { raise ActiveRecord::ConnectionNotEstablished, "stop failed before commit" }
      OpAuthorityStopCommitter.stub(:stop_root, failure) do
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 500, browser.response.status
      if realm == "app"
        assert_equal "text/plain", browser.response.media_type
        assert_equal I18n.t("sign.shared.sign_out.unavailable_description", locale: :en), browser.response.body
      end

      assert_nil browser.response.location
      assert_not_predicate root.reload, :revoked?
      assert_predicate grant.reload, :active?
      assert_predicate browser.cookies[AuthenticationCookieName.access], :present?
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
    end

    test "#{realm} an unknown commit keeps the browser and a retry observes the committed stop" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      original_new = AuthenticationLogoutCurrentSession.method(:new)
      factory = ->(**arguments) { CommittedUnknown.new(original_new.call(**arguments)) }
      AuthenticationLogoutCurrentSession.stub(:new, factory) do
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 503, browser.response.status
      assert_nil browser.response.location
      assert_predicate root.reload, :revoked?
      assert_predicate browser.cookies[AuthenticationCookieName.access], :present?
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      stops = config.fetch(:stop).count
      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 200, browser.response.status
      assert_equal "text/plain", browser.response.media_type
      assert_equal "You are already signed out.", browser.response.body

      assert_equal stops, config.fetch(:stop).count
    end

    test "#{realm} a notice store failure after commit renders the signed-out page" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      client = OidcClientRegistry.find!("core-#{realm}-jp")
      grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => root.id, :device_session_id => root.device_session_id,
        :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: root.subject_public_id,
          sid: grant.public_id, auth_time: grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: root.device_session.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      Valkey::AuthState::SignOutNoticeStore.stub(:new, FailingNoticeStore.new) do
        browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
      end

      assert_equal 200, browser.response.status
      assert_equal "text/plain", browser.response.media_type
      assert_equal I18n.t("sign.shared.sign_out.completed_description", locale: :en), browser.response.body
      assert_nil browser.response.location
      assert_predicate root.reload, :revoked?
      assert_predicate grant.reload, :revoked?
      assert_not browser.cookies[AuthenticationCookieName.access].present?
      assert_equal 1, config.fetch(:target).where(root_id: root.id).count
    end

    test "#{realm} confirmation stops the current root and its grants through the Visa OP" do
      actor = { "app" => "logout-1001", "org" => "logout-1002" }.fetch(realm)
      predecessor = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      other_root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value),
        :device_session => config.fetch(:device).create!(
          subject_public_id: actor,
        ),
      )
      predecessor.rotate_refresh_token!
      rotated = config.fetch(:token).rotate_refresh!(presented_refresh_digest: predecessor.reload.refresh_token_digest)

      assert_equal :rotated, rotated.fetch(:status)
      current = rotated.fetch(:token)

      assert_equal predecessor.device_session_id, current.device_session_id

      client = OidcClientRegistry.find!("core-#{realm}-jp")
      origin = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => current.id,
        :device_session_id => current.device_session_id, :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: origin,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: origin.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: current.subject_public_id,
          sid: origin.public_id, auth_time: origin.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      client = OidcClientRegistry.find!("warp-#{realm}-jp")
      sibling = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => current.id,
        :device_session_id => current.device_session_id, :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: sibling,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: sibling.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: current.subject_public_id,
          sid: sibling.public_id, auth_time: sibling.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      client = OidcClientRegistry.find!("warp-#{realm}-jp")
      other_grant = config.fetch(:grant).create!(
        :authentication_epoch => 0, config.fetch(:root) => other_root.id,
        :device_session_id => other_root.device_session_id, :oidc_client_id => client.client_id,
        :oidc_scope => "openid profile", :oidc_jti => SecureRandom.uuid, :oidc_nonce => SecureRandom.hex(16),
        :oidc_auth_time => 1.minute.ago, :refresh_token_expires_at => 10.minutes.from_now,
      )
      resource_type = config.fetch(:resource_type)
      config.fetch(:hint).create!(
        grant: other_grant,
        id_token: OidcIdTokenIssuer.call(
          resource_type:, client:, nonce: other_grant.oidc_nonce, issued_at: Time.current,
          expires_at: 10.minutes.from_now, issuer: OidcIssuer.for_resource_type(resource_type),
          jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
          subject: other_root.subject_public_id,
          sid: other_grant.public_id, auth_time: other_grant.oidc_auth_time,
          acr: "aal1", amr: ["pwd"],
        ),
      )
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor.to_s, resource_type: type, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: current.device_session.public_id,
        oidc_jti: current.oidc_jti, authentication_context: current.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get("/oidc/logout", params: { ri: "jp", lx: "en" })

      assert_equal 200, browser.response.status
      assert_predicate browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY], :present?
      browser.post("/oidc/logout/confirmation?ri=jp")

      assert_equal 303, browser.response.status
      assert_predicate current.reload, :revoked?
      assert_equal 1, config.fetch(:target).where(root_id: current.id).count
      assert_equal 0, config.fetch(:target).where(root_id: predecessor.id).count
      assert_predicate current.device_session.reload, :usable?
      assert_predicate origin.reload, :revoked?
      assert_predicate sibling.reload, :revoked?
      assert_predicate other_root.reload, :currently_usable?
      assert_predicate other_grant.reload, :active?
      assert_equal 2, config.fetch(:participant).where(grant_id: [origin.id, sibling.id]).count
    end

    test "#{realm} no-hint GET without a root preserves an existing pending logout and auth cookies" do
      client_id = "base-#{realm}-ww"
      client = OidcClientRegistry.find!(client_id)
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      browser = open_session
      browser.host!(host)
      browser.https!
      actor = (realm == "app") ? "logout-1001" : "logout-1002"
      device = config.fetch(:device).create!(subject_public_id: actor)
      root = config.fetch(:token).create!(
        :authentication_epoch => 0, config.fetch(:owner) => actor,
        config.fetch(:kind) => config.fetch(:kind_value), :device_session => device,
      )
      resource_type = config.fetch(:resource_type)
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: actor, resource_type:, issued_at: Time.current,
        access_token_ttl: 60.seconds, session_public_id: device.public_id,
        oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      browser.get(
        "/oidc/logout",
        params: {
          client_id:,
          post_logout_redirect_uri: client.post_logout_redirect_uris.first,
          state: "existing-pending-state",
          ri: "jp",
          lx: "en",
        },
      )

      assert_equal 303, browser.response.status
      pending_request = browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]

      assert_predicate pending_request, :present?
      browser.cookies.delete(AuthenticationCookieName.access)
      browser.cookies.delete(AuthenticationCookieName.refresh)
      browser.cookies.delete(AuthenticationCookieName.dbsc)
      before = config.fetch(:stop).count

      browser.get(
        "/oidc/logout",
        params: {
          client_id: client_id,
          post_logout_redirect_uri: client.post_logout_redirect_uris.first,
          state: "cross-site-state",
          ri: "jp",
          lx: "en",
        },
        headers: {
          "Sec-Fetch-Mode" => "navigate",
          "Sec-Fetch-Dest" => "document",
          "Sec-Fetch-Site" => "cross-site",
        },
      )

      assert_equal(((realm == "app") ? 403 : 303), browser.response.status)
      set_cookie = Array(browser.response.headers["Set-Cookie"]).join("\n")

      assert_not_includes set_cookie, AuthenticationCookieName.access
      assert_not_includes set_cookie, AuthenticationCookieName.refresh
      assert_not_includes set_cookie, AuthenticationCookieName.dbsc
      assert_equal pending_request, browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]
      assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_COMPLETED_SESSION_KEY]
      assert_equal before, config.fetch(:stop).count
    end

    test "#{realm} GET logout refuses non-document, non-navigate and speculative Fetch Metadata requests" do
      client_id = "base-#{realm}-ww"
      client = OidcClientRegistry.find!(client_id)
      host = Rails.configuration.x.boot_config.fetch(:hosts).public_send(config.fetch(:visa_host)).host
      rejected_headers = [
        { "Sec-Fetch-Mode" => "no-cors", "Sec-Fetch-Dest" => "image", "Sec-Fetch-Site" => "cross-site" },
        { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "iframe", "Sec-Fetch-Site" => "cross-site" },
        { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document", "Sec-Purpose" => "prefetch" },
      ]

      rejected_headers.each do |headers|
        browser = open_session
        browser.host!(host)
        browser.https!
        browser.get(
          "/oidc/logout",
          params: {
            client_id: client_id,
            post_logout_redirect_uri: client.post_logout_redirect_uris.first,
            state: "rejected-state",
            ri: "jp",
            lx: "en",
          },
          headers: headers,
        )

        assert_equal 403, browser.response.status
        assert_nil browser.response.location
        assert_includes browser.response.headers["Cache-Control"], "no-store"
        set_cookie = Array(browser.response.headers["Set-Cookie"]).join("\n")

        assert_not_includes set_cookie, AuthenticationCookieName.access
        assert_not_includes set_cookie, AuthenticationCookieName.refresh
        assert_not_includes set_cookie, AuthenticationCookieName.dbsc
      end
    end
  end

  private

  def app_logout_browser
    open_session.tap do |browser|
      browser.host!(Rails.configuration.x.boot_config.fetch(:hosts).visa_service.host)
      browser.https!
    end
  end

  def app_logout_return_fields(client)
    { client_id: client.client_id,
      post_logout_redirect_uri: client.post_logout_redirect_uris.first,
      state: "rp-state+space /",
      ri: "jp", }
  end

  def app_cross_site_navigation_headers
    { "Sec-Fetch-Site" => "cross-site", "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
  end

  def app_logout_hint(root, client)
    grant = OpAppGrant.create!(
      client_token_id: root.id, device_session_id: root.device_session_id,
      authentication_epoch: root.authentication_epoch, oidc_client_id: client.client_id,
      oidc_scope: "openid", oidc_jti: SecureRandom.uuid, oidc_nonce: SecureRandom.hex(16),
      oidc_auth_time: 1.minute.ago, refresh_token_expires_at: 10.minutes.from_now,
    )
    OidcIdTokenIssuer.call(
      resource_type: "client", client:, nonce: grant.oidc_nonce, issuer: OidcIssuer.for_resource_type("client"),
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"), subject: root.subject_public_id,
      sid: grant.public_id, auth_time: grant.oidc_auth_time, acr: "aal1", amr: ["pwd"],
    )
  end

  def app_logout_access_cookie(root)
    claims = AuthorizationTokenClaims.build(
      resource: nil, resource_type: "client", subject: root.subject_public_id, issued_at: Time.current,
      access_token_ttl: 60.seconds, session_public_id: root.device_session_record.public_id,
      oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
    )
    credential = JitSecurityJwtKeyring.encode(
      claims, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
              issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
    )
    host = Rails.configuration.x.boot_config.fetch(:hosts).visa_service.host
    Rack::Test::Cookie.new(
      "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
    )
  end

  def assert_app_logout_auth_cookies_untouched(browser)
    set_cookie = Array(browser.response.headers["Set-Cookie"]).join("\n")

    [AuthenticationCookieName.access, AuthenticationCookieName.refresh, AuthenticationCookieName.dbsc].each do |name|
      assert_not_includes set_cookie, name
    end
  end

  def assert_app_logout_return(browser, fields)
    assert_equal 303, browser.response.status
    target = URI.parse(browser.response.location)
    query = Rack::Utils.parse_query(target.query)

    assert_equal fields.fetch(:state), query.delete("state")
    target.query = query.to_query.presence

    assert_equal fields.fetch(:post_logout_redirect_uri), target.to_s
  end

  class UncommittedUnknown
    def call
      raise AuthenticationLogoutCurrentSession::CommitOutcomeUnknown, "commit outcome unavailable"
    end
  end

  class CommittedPrecondition
    def initialize(operation) = @operation = operation

    def call
      @operation.call
      raise AuthenticationLogoutCurrentSession::PreconditionFailed, "device changed"
    end
  end

  class CommittedUnknown
    def initialize(operation) = @operation = operation

    def call
      @operation.call
      raise AuthenticationLogoutCurrentSession::CommitOutcomeUnknown, "commit outcome unavailable"
    end
  end

  class FailingNoticeStore
    def issue!(**) = raise(Umaxica::Valkey::Unavailable, "notice storage unavailable")
  end
end

# rubocop:enable I18n/RailsI18n/DecorateString
