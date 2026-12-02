# frozen_string_literal: true

require "test_helper"

class OidcLogoutUnboundRetryTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    host!(OidcIssuer.host_for_resource_type("client"))
    https!
  end

  test "a signed-out app browser can restart an abandoned logout with a new state" do
    client = OidcClientRegistry.find!("core-app-jp")
    return_uri = client.post_logout_redirect_uris.first
    fields = { client_id: client.client_id, post_logout_redirect_uri: return_uri, state: "abandoned", ri: "jp" }
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document", "Sec-Fetch-Site" => "cross-site" }

    get "/oidc/logout", params: fields, headers: navigation

    assert_response :ok
    assert_select "form[action*='/oidc/logout/confirmation']"

    retry_fields = fields.merge(state: "replacement")
    get "/oidc/logout", params: retry_fields, headers: navigation.merge("Sec-Fetch-Dest" => "iframe")

    assert_response :forbidden

    get "/oidc/logout", params: retry_fields, headers: navigation

    assert_response :ok
    nonce = assert_select("form input[name=logout_confirmation_nonce]", count: 1).first["value"]

    assert_no_difference "OpAppAuthorityStop.count" do
      post "/oidc/logout/confirmation", params: { ri: "jp" }

      assert_response :forbidden

      post "/oidc/logout/confirmation", params: { ri: "jp", logout_confirmation_nonce: nonce }

      assert_response :see_other
      assert_equal "replacement", Rack::Utils.parse_nested_query(URI.parse(response.location).query).fetch("state")
    end
  end

  test "a new valid hint from the same RP replaces an abandoned unbound confirmation" do
    first = hinted_logout_fields(create_root)
    second = hinted_logout_fields(create_root)

    get "/oidc/logout", params: first

    assert_response :ok
    assert_nil pending_logout["root_public_id"]

    get "/oidc/logout", params: second

    assert_response :ok
    assert_nil pending_logout["root_public_id"]
    old_nonce = assert_select("input[name=logout_confirmation_nonce]", count: 1).first["value"]
    get "/oidc/logout", params: first

    assert_response :ok
    assert_equal first.fetch(:state), pending_logout.fetch("state")
    new_nonce = assert_select("input[name=logout_confirmation_nonce]", count: 1).first["value"]

    assert_not_equal old_nonce, new_nonce
    assert_no_difference "OpAppAuthorityStop.count" do
      post "/oidc/logout/confirmation", params: { ri: "jp", logout_confirmation_nonce: old_nonce }

      assert_response :forbidden
      assert_equal new_nonce, pending_logout.fetch("confirmation_nonce")
    end
  end

  test "an expired access cookie omitted by the browser leaves a refresh-only confirmation with Cancel" do
    root = create_root
    # Rack sends the supplied cookies regardless of SameSite. Model the jar after access expiry.
    cookies[AuthenticationCookieName.refresh] = root.rotate_refresh_token!
    fields = hinted_logout_fields(root)
    before = root.reload.attributes

    assert_no_difference ["ClientToken.count", "ClientOidcLogoutOperation.count", "OpAppAuthorityStop.count"] do
      get "/oidc/logout", params: fields

      assert_response :see_other
      assert_equal root.public_id, pending_logout.fetch("root_public_id")
      assert_equal root.device_session.public_id, pending_logout.fetch("device_session_public_id")
      assert_predicate pending_logout["grant_public_id"], :present?
      assert_auth_cookies_untouched
      follow_redirect!

      assert_response :ok
      assert_select "button[name=decision][value=cancel]", count: 1
      assert_auth_cookies_untouched
    end

    assert_equal before, root.reload.attributes
    assert_nil root.rotated_at
    assert_equal root.id, root.device_session.reload.current_refresh_token_id

    assert_no_difference "OpAppAuthorityStop.count" do
      post "/oidc/logout/confirmation", params: { ri: "jp", decision: "cancel" }

      assert_response :see_other
      assert_equal fields.fetch(:state), Rack::Utils.parse_query(URI.parse(response.location).query).fetch("state")
    end
    replacement_id = root.device_session.reload.current_refresh_token_id

    assert_not_equal root.id, replacement_id
    assert_predicate root.reload.rotated_at, :present?
    replacement = ClientToken.find(replacement_id)

    assert_predicate replacement, :active_status?
    assert ClientOidcLogoutOperation.exists?(root_public_id: replacement.public_id, outcome: "cancelled")
  end

  %i(invalid rotated revoked non_current unusable_device).each do |condition|
    test "a #{condition} refresh cookie leaves the confirmation unbound" do
      root = create_root
      refresh = root.rotate_refresh_token!
      fields = hinted_logout_fields(root)
      case condition
      when :invalid
        refresh, = ClientToken.generate_refresh_token(public_id: root.public_id)
      when :rotated
        root.update!(rotated_at: Time.current)
      when :revoked
        root.revoke!
      when :non_current
        other_root = create_root(device: root.device_session)
        other_root.rotate_refresh_token!
      when :unusable_device
        root.device_session.revoke!
      end
      cookies[AuthenticationCookieName.refresh] = refresh

      assert_no_difference ["ClientToken.count", "ClientOidcLogoutOperation.count", "OpAppAuthorityStop.count"] do
        get "/oidc/logout", params: fields

        assert_response :ok
        assert_nil pending_logout["root_public_id"]
        assert_nil pending_logout["grant_public_id"]
        assert_select "button[name=decision][value=cancel]", count: 0
        assert_auth_cookies_untouched
      end
    end
  end

  test "the refresh-only confirmation stops the successor rotated by its POST" do
    root = create_root
    cookies[AuthenticationCookieName.refresh] = root.rotate_refresh_token!
    get "/oidc/logout", params: hinted_logout_fields(root)

    assert_response :see_other
    assert_difference "OpAppAuthorityStop.count", 1 do
      post "/oidc/logout/confirmation", params: { ri: "jp" }

      assert_response :see_other
    end
    successor = ClientToken.find(root.device_session.reload.current_refresh_token_id)

    assert_not_equal root.id, successor.id
    assert_predicate successor, :revoked?
    assert ClientOidcLogoutOperation.exists?(root_public_id: successor.public_id, outcome: "stopped")
  end

  test "a refresh-only confirmation refuses another request's rotation of the bound root" do
    root = create_root
    cookies[AuthenticationCookieName.refresh] = root.rotate_refresh_token!
    get "/oidc/logout", params: hinted_logout_fields(root)

    assert_response :see_other
    rotation = ClientToken.rotate_refresh!(presented_refresh_digest: root.reload.refresh_token_digest)
    cookies[AuthenticationCookieName.refresh] = rotation.fetch(:refresh_token)

    assert_no_difference ["OpAppAuthorityStop.count", "ClientOidcLogoutOperation.count"] do
      post "/oidc/logout/confirmation", params: { ri: "jp" }

      assert_response :forbidden
    end
  end

  test "a bound pending request refuses a valid retry for a different grant or device" do
    root = create_root
    refresh = root.rotate_refresh_token!
    cookies[AuthenticationCookieName.refresh] = refresh
    get "/oidc/logout", params: hinted_logout_fields(root)

    assert_response :see_other
    original = pending_logout.deep_dup
    OpAppGrant.find_by!(public_id: original.fetch("grant_public_id")).update!(revoked_at: Time.current)
    get "/oidc/logout", params: hinted_logout_fields(root)

    assert_response :forbidden
    assert_equal original, pending_logout

    other_root = create_root
    cookies[AuthenticationCookieName.refresh] = other_root.rotate_refresh_token!
    get "/oidc/logout", params: hinted_logout_fields(other_root)

    assert_response :forbidden
    assert_equal original, pending_logout
  end

  private

  def create_root(device: nil)
    device ||= ClientDeviceSession.create!(subject_public_id: SecureRandom.uuid)
    ClientToken.create!(
      authentication_epoch: 0, subject_public_id: device.subject_public_id, device_session: device,
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )
  end

  def hinted_logout_fields(root)
    client = OidcClientRegistry.find!("base-app-ww")
    grant = OpAppGrant.create!(
      client_token_id: root.id, device_session_id: root.device_session_id,
      authentication_epoch: root.authentication_epoch,
      oidc_client_id: client.client_id, oidc_scope: "openid", oidc_jti: SecureRandom.uuid,
      oidc_nonce: SecureRandom.hex(16), oidc_auth_time: 1.minute.ago, refresh_token_expires_at: 10.minutes.from_now,
    )
    hint = OidcIdTokenIssuer.call(
      resource_type: "client", client:, nonce: grant.oidc_nonce, subject: root.subject_public_id,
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

  def pending_logout
    request.session.fetch(SignOidcLogout::OIDC_LOGOUT_REQUEST_SESSION_KEY)
  end

  def assert_auth_cookies_untouched
    set_cookie = Array(response.headers["Set-Cookie"]).join("\n")

    [AuthenticationCookieName.access, AuthenticationCookieName.refresh, AuthenticationCookieName.dbsc].each do |name|
      assert_not_includes set_cookie, "#{name}="
    end
  end
end
