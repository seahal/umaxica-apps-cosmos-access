# frozen_string_literal: true

require "test_helper"

class OpExistingSessionLogoutTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  test "logout confirmation without a staged request cannot stop either realm's root" do
    ["client", "operator"].each do |type|
      browser = open_session
      browser.host!(OidcIssuer.host_for_resource_type(type))
      browser.https!
      before = [ClientToken.count, OperatorToken.count, ClientChronicle.count, OperatorChronicle.count]

      browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

      assert_equal 422, browser.response.status
      assert_equal before, [ClientToken.count, OperatorToken.count, ClientChronicle.count, OperatorChronicle.count]
      assert_not ClientToken.find(ActiveRecord::FixtureSet.identify(:one)).revoked?
      assert_not OperatorToken.find(ActiveRecord::FixtureSet.identify(:one)).revoked?
    end
  end

  test "operator end-session POST with an unknown client cannot stop an existing root" do
    browser = open_session
    host = OidcIssuer.host_for_resource_type("operator")
    browser.host!(host)
    browser.https!
    root = OperatorToken.find(ActiveRecord::FixtureSet.identify(:one))

    browser.post(
      "/oidc/logout",
      params: {
        client_id: "unknown-operator-client",
        post_logout_redirect_uri: "https://rp.example.test/signed-out",
      },
    )

    assert_equal 400, browser.response.status
    assert_nil browser.response.location
    assert_not root.reload.revoked?
  end

  test "a staged logout cannot be confirmed using a different device credential" do
    browser = open_session
    host = OidcIssuer.host_for_resource_type("client")
    browser.host!(host)
    browser.https!
    [:one, :two].each do |fixture|
      root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(fixture))
      payload = AuthorizationTokenClaims.build(
        resource: nil, subject: root.subject_public_id.to_s, resource_type: "client",
        issued_at: Time.current, access_token_ttl: 60.seconds,
        session_public_id: root.device_session.public_id, oidc_jti: root.oidc_jti,
        authentication_context: AuthenticationContextValue::NORMAL_KEY,
      )
      credential = JitSecurityJwtKeyring.encode(
        payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
                 issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
      )
      browser.cookies << Rack::Test::Cookie.new(
        "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
      )
      next unless fixture == :one

      browser.get("/oidc/logout?ri=jp&lx=en")

      assert_equal 200, browser.response.status
    end

    browser.post("/oidc/logout/confirmation?ri=jp&lx=en")

    assert_equal 403, browser.response.status
    [:one, :two].each do |fixture|
      root = ClientToken.includes(:device_session).find(ActiveRecord::FixtureSet.identify(fixture))

      assert_not root.revoked?
      assert_not root.device_session.revoked?
    end
  end

  test "both realms confirm logout with valid or expired existing OP credentials and retain scalar audit history" do
    [["client", ClientToken, OpAppAuthorityStop, ClientChronicle, ClientChronicleEvent::LOGGED_OUT],
     ["operator", OperatorToken, OpOrgAuthorityStop, OperatorChronicle,
      OperatorChronicleEvent::LOGGED_OUT,],].each do |type, model, stops, audit_class, event_id|
      [[:one, Time.current], [:two, 5.minutes.ago]].each do |fixture, issued_at|
        root = model.includes(:device_session).find(ActiveRecord::FixtureSet.identify(fixture))
        root.update!(authentication_context: "normal") if type == "operator"
        browser = logout_browser(root, type, issued_at)
        before = stops.count

        browser.get("/oidc/logout?ri=jp&lx=en")

        assert_equal 200, browser.response.status
        assert_not root.reload.revoked?
        events = audit_class.where(
          event_id: event_id, subject_reference_kind: :governance_public_id, subject_public_id: root.subject_public_id,
        )
        assert_difference -> { events.count }, 1 do
          browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
        end
        assert_equal root.subject_public_id, events.order(id: :desc).first!.actor_public_id

        assert_equal 303, browser.response.status
        assert_predicate root.reload, :revoked?
        assert_not_predicate root.device_session.reload, :revoked?
        assert_equal before + 1, stops.count
        stop = stops.includes(:root_targets).order(id: :desc).first!

        assert_equal root.subject_public_id, stop.principal_public_id
        assert_equal [root.id], stop.root_targets.map(&:root_id)
        assert_predicate browser.cookies[AuthenticationCookieName.access], :blank?
        assert_predicate browser.cookies[AuthenticationCookieName.refresh], :blank?
        assert_includes browser.response.headers["Set-Cookie"].to_s, "#{AuthenticationCookieName.access}=;"

        completion_uri = URI.parse(browser.response.location)

        assert_equal OidcIssuer.host_for_resource_type(type), completion_uri.host
        assert_equal "/oidc/logout/completion", completion_uri.path
        assert_equal({ "ri" => "jp" }, Rack::Utils.parse_nested_query(completion_uri.query.to_s))
        browser.get(completion_uri.request_uri)

        assert_equal 200, browser.response.status
        assert_equal "text/plain", browser.response.media_type
        assert_includes browser.response.headers.fetch("Cache-Control"), "no-store"
        assert_predicate browser.response.body, :present?
      end
    end
  end

  test "a failed audit insert keeps logout successful and queues the original reference" do
    [["client", ClientToken, ClientChronicle],
     ["operator", OperatorToken, OperatorChronicle],].each do |type, model, audit_class|
      root = model.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      browser = logout_browser(root, type, Time.current)
      browser.get("/oidc/logout?ri=jp&lx=en")

      assert_equal 200, browser.response.status
      outbox = ChronicleOutboxEntry.where(event: AuthenticationAuditWriter::WRITE_FAILED_EVENT, status: "pending")

      assert_difference -> { outbox.count }, 1 do
        audit_class.stub(:create!, ->(*) { raise ActiveRecord::StatementInvalid, "audit insert failed" }) do
          browser.post("/oidc/logout/confirmation?ri=jp&lx=en")
        end
      end

      assert_equal 303, browser.response.status
      assert_predicate root.reload, :revoked?
      entry = outbox.order(id: :desc).first!

      assert_equal root.subject_public_id, entry.payload.fetch("resource_id")
      assert_equal root.subject_public_id, entry.payload.fetch("actor_id")
    end
  end

  private

  def logout_browser(root, type, issued_at)
    payload = AuthorizationTokenClaims.build(
      resource: nil, subject: root.subject_public_id, resource_type: type,
      issued_at: issued_at, access_token_ttl: 60.seconds,
      session_public_id: root.device_session.public_id, oidc_jti: root.oidc_jti,
      authentication_context: AuthenticationContextValue::NORMAL_KEY,
    )
    credential = JitSecurityJwtKeyring.encode(
      payload, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
               issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(type),
    )
    host = OidcIssuer.host_for_resource_type(type)
    browser = open_session
    browser.host!(host)
    browser.https!
    browser.cookies << Rack::Test::Cookie.new(
      "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(credential)}", URI.parse("https://#{host}/"),
    )
    browser
  end
end
