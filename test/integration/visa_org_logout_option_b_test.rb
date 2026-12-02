# frozen_string_literal: true

require "test_helper"

class VisaOrgLogoutOptionBTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(operator_tokens operator_device_sessions operator_token_binding_methods)

  setup do
    host!(OidcIssuer.host_for_resource_type("operator"))
    https!
  end

  test "cross-site hinted logout renders an unbound confirmation and stops only on POST" do
    root = create_root
    fields = hinted_logout_fields(root)
    browser = open_session
    browser.host!(OidcIssuer.host_for_resource_type("operator"))
    browser.https!
    before = root.reload.attributes
    stops = OpOrgAuthorityStop.count

    browser.get(
      "/oidc/logout", params: fields,
                      headers: {
                        "Sec-Fetch-Mode" => "navigate",
                        "Sec-Fetch-Dest" => "document",
                        "Sec-Fetch-Site" => "cross-site",
                      },
    )

    assert_equal 200, browser.response.status
    assert_match "text/html", browser.response.media_type
    assert_includes browser.response.body, I18n.t("sign.shared.sign_out.title")
    assert_not_includes browser.response.body, "text/plain"
    assert_nil browser.request.session[SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY]["root_public_id"]
    assert_equal before, root.reload.attributes
    assert_equal stops, OpOrgAuthorityStop.count

    set_access_cookie(browser, root)
    OidcBackchannelLogoutClient.stub(:call, :acknowledged) do
      browser.post("/oidc/logout/confirmation?ri=jp")
    end

    assert_equal 303, browser.response.status
    assert_predicate root.reload, :revoked?
    assert_operator OpOrgAuthorityStop.count, :>, stops
  end

  test "unhinted logout confirms before stopping the current ORG root" do
    root = create_root
    client = OidcClientRegistry.find!("core-org-jp")
    fields = {
      client_id: client.client_id,
      post_logout_redirect_uri: client.post_logout_redirect_uris.first,
      state: "org-logout-state",
      ri: "jp",
    }
    browser = open_session
    browser.host!(OidcIssuer.host_for_resource_type("operator"))
    browser.https!
    set_access_cookie(browser, root)
    stops = OpOrgAuthorityStop.count

    browser.get("/oidc/logout", params: fields)

    assert_equal 303, browser.response.status
    assert_not_equal fields.fetch(:post_logout_redirect_uri), browser.response.location
    assert_predicate root.reload, :currently_usable?
    browser.follow_redirect!

    assert_equal 200, browser.response.status,
                 browser.response.location
    assert_match "text/html", browser.response.media_type
    OidcBackchannelLogoutClient.stub(:call, :acknowledged) do
      browser.post("/oidc/logout/confirmation?ri=jp")
    end

    assert_equal 303, browser.response.status
    assert_predicate root.reload, :revoked?
    assert_operator OpOrgAuthorityStop.count, :>, stops
  end

  test "GET with only an ORG refresh cookie does not rotate or mutate the root" do
    root = create_root
    refresh = root.rotate_refresh_token!
    fields = hinted_logout_fields(root)
    browser = open_session
    browser.host!(OidcIssuer.host_for_resource_type("operator"))
    browser.https!
    browser.cookies[AuthenticationCookieName.refresh] = refresh
    before = root.reload.attributes
    token_count = OperatorToken.count
    operations = OperatorOidcLogoutOperation.count
    stops = OpOrgAuthorityStop.count

    browser.get("/oidc/logout", params: fields)

    assert_equal 303, browser.response.status
    assert_equal before, root.reload.attributes
    assert_equal token_count, OperatorToken.count
    assert_equal operations, OperatorOidcLogoutOperation.count
    assert_equal stops, OpOrgAuthorityStop.count
    assert_nil browser.response.cookies[AuthenticationCookieName.access]
    assert_nil browser.response.cookies[AuthenticationCookieName.refresh]
  end

  private

  def create_root
    subject = SecureRandom.uuid
    device = OperatorDeviceSession.create!(subject_public_id: subject)
    OperatorToken.create!(authentication_epoch: 0, subject_public_id: subject, device_session: device)
  end

  def hinted_logout_fields(root)
    client = OidcClientRegistry.find!("base-org-ww")
    grant = OpOrgGrant.create!(
      authentication_epoch: root.authentication_epoch,
      operator_token_id: root.id,
      device_session_id: root.device_session_id,
      oidc_client_id: client.client_id,
      oidc_scope: "openid",
      oidc_jti: SecureRandom.uuid,
      oidc_nonce: SecureRandom.hex(16),
      oidc_auth_time: 1.minute.ago,
      refresh_token_expires_at: 10.minutes.from_now,
    )
    hint = OidcIdTokenIssuer.call(
      resource_type: "operator", client:, nonce: grant.oidc_nonce, subject: root.subject_public_id,
      sid: grant.public_id, auth_time: grant.oidc_auth_time, acr: "aal1", amr: ["pwd"],
    )
    {
      id_token_hint: hint,
      client_id: client.client_id,
      post_logout_redirect_uri: client.post_logout_redirect_uris.first,
      state: SecureRandom.urlsafe_base64(32),
      ri: "jp",
    }
  end

  def set_access_cookie(browser, root)
    host = OidcIssuer.host_for_resource_type("operator")
    payload = AuthorizationTokenClaims.build(
      resource: nil,
      subject: root.subject_public_id,
      resource_type: "operator",
      issued_at: Time.current,
      access_token_ttl: 60.seconds,
      session_public_id: root.device_session.public_id,
      oidc_jti: root.oidc_jti,
      authentication_context: root.strict_authentication_context_value.to_s,
    )
    access = JitSecurityJwtKeyring.encode(
      payload,
      typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
      issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("operator"),
    )
    browser.cookies << Rack::Test::Cookie.new(
      "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(access)}", URI.parse("https://#{host}/"),
    )
  end
end
