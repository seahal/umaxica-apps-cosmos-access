# frozen_string_literal: true

require "test_helper"

class OpBrowserRefreshRotationTest < ActiveSupport::TestCase
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  test "typed browser rotation preserves identity and rolls back when response construction fails" do
    [["client", ClientToken], ["operator", OperatorToken]].each do |type, root_class|
      root = root_class.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      original = root.rotate_refresh_token!
      original_id = root.id
      before = root_class.count

      assert_raises(RuntimeError) do
        AuthRefreshTokenIssuer.call(
          refresh_token: original, resource_type: type,
          response_builder: ->(*) { raise RuntimeError, "response signing unavailable" },
        )
      end

      assert_nil root.reload.rotated_at
      assert_equal original_id, root.device_session.reload.current_refresh_token_id
      assert_equal before, root_class.count
      result = AuthRefreshTokenIssuer.call(
        refresh_token: original, resource_type: type,
        response_builder: ->(replacement, _) { { principal: replacement.subject_public_id } },
      )

      assert_predicate result, :success?, result.reason.to_s
      assert_equal root.subject_public_id, result.response.fetch(:principal)
      assert_equal root.device_session_id, result.token.device_session_id
      assert_not_equal original, result.refresh_token
      assert_equal result.token.id, root.device_session.reload.current_refresh_token_id
    end
  end

  test "wrong realm cannot find or rotate a browser refresh credential" do
    root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
    original = root.rotate_refresh_token!
    result = AuthRefreshTokenIssuer.call(refresh_token: original, resource_type: "operator")

    assert_not result.success?
    assert_nil root.reload.rotated_at
    assert_equal root.id, root.device_session.reload.current_refresh_token_id
  end

  test "browser refresh replay stops its real device and grants without retired identity models" do
    [["client", ClientToken, OpAppGrant], ["operator", OperatorToken, OpOrgGrant]].each do |type, roots, grants|
      root = roots.includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if type == "operator"
      grant = grants.create!(
        **((type == "client") ? { client_token_id: root.id } : { operator_token_id: root.id }),
        device_session_id: root.device_session_id,
        authentication_epoch: root.authentication_epoch,
        oidc_client_id: ((type == "client") ? "core-app-jp" : "core-org-jp"),
        refresh_token_expires_at: 1.hour.from_now,
      )
      original = root.rotate_refresh_token!
      rotation = AuthRefreshTokenIssuer.call(refresh_token: original, resource_type: type)

      assert_predicate rotation, :success?, rotation.reason.to_s
      result = AuthRefreshTokenIssuer.call(refresh_token: original, resource_type: type)

      assert_not result.success?
      assert_equal :refresh_token_reuse_detected, result.reason
      assert_predicate rotation.token.reload, :revoked?
      assert_not root.device_session.reload.usable?
      assert_predicate grant.reload, :revoked?
      sibling = roots.find(ActiveRecord::FixtureSet.identify(:two))

      assert_not sibling.revoked?
    end
  end

  test "verified replay of rotated roots stops the device before mode-specific preconditions" do
    modes = [
      [:nothing, ClientTokenBindingMethod::NOTHING, ClientTokenDbscStatus::NOTHING, nil],
      [:legacy, ClientTokenBindingMethod::LEGACY, ClientTokenDbscStatus::PENDING, nil],
      [:dbsc, ClientTokenBindingMethod::DBSC, ClientTokenDbscStatus::ACTIVE, nil],
      [:dpop, ClientTokenBindingMethod::NOTHING, ClientTokenDbscStatus::NOTHING, "bound-jkt"],
    ]

    modes.each do |mode, binding, status, dpop_jkt|
      subject = "refresh-replay-#{mode}-#{SecureRandom.hex(6)}"
      device = ClientDeviceSession.create!(subject_public_id: subject)
      root = ClientToken.create!(
        subject_public_id: subject, device_session: device, authentication_epoch: 0,
        discard_at: 1.day.from_now, purge_eligible_at: 2.days.from_now,
        user_token_binding_method_id: binding, user_token_dbsc_status_id: status,
        dbsc_session_id: (mode == :dbsc) ? SecureRandom.uuid : nil,
        dpop_jkt:,
      )
      original_refresh = root.rotate_refresh_token!
      rotation = AuthRefreshTokenIssuer.call(
        refresh_token: original_refresh, resource_type: "client", precondition: ->(_current_root) { },
      )

      assert_predicate rotation, :success?, "#{mode} root should complete its current-root refresh"
      precondition_calls = 0
      replay = AuthRefreshTokenIssuer.call(
        refresh_token: original_refresh, resource_type: "client",
        precondition: ->(_current_root) {
          precondition_calls += 1
          raise RuntimeError, "rotated root reached preconditions"
        },
      )

      assert_equal :refresh_token_reuse_detected, replay.reason, mode.to_s
      assert_equal 0, precondition_calls, "#{mode} replay must stop before current-root checks"
      assert_predicate rotation.token.reload, :revoked?, mode.to_s
      assert_not device.reload.usable?, mode.to_s
    end
  end
end

class OpBrowserRefreshReplayIntegrationTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = %w(client_tokens operator_tokens client_device_sessions operator_device_sessions)

  setup { https! }

  test "DBSC-bound refresh replay stops only its App or Org device and clears browser state" do
    configurations = [
      {
        type: "client",
        roots: ClientToken,
        devices: ClientDeviceSession,
        grants: OpAppGrant,
        host_key: "PRIVATE_VISA_SERVICE_URL",
        route: :visa_app_edge_v0_token_refresh_path,
        binding_key: :user_token_binding_method_id,
        binding: ClientTokenBindingMethod::DBSC,
        status_key: :user_token_dbsc_status_id,
        status: ClientTokenDbscStatus::ACTIVE,
      },
      {
        type: "operator",
        roots: OperatorToken,
        devices: OperatorDeviceSession,
        grants: OpOrgGrant,
        host_key: "PRIVATE_VISA_STAFF_URL",
        route: :visa_org_edge_v0_token_refresh_path,
        binding_key: :staff_token_binding_method_id,
        binding: OperatorTokenBindingMethod::DBSC,
        status_key: :staff_token_dbsc_status_id,
        status: OperatorTokenDbscStatus::ACTIVE,
      },
    ]

    configurations.each do |config|
      root = config.fetch(:roots).includes(:device_session).find(ActiveRecord::FixtureSet.identify(:one))
      root.update!(authentication_context: "normal") if config.fetch(:type) == "operator"
      browser_secret = SecureRandom.urlsafe_base64(32)
      root.update!(
        config.fetch(:binding_key) => config.fetch(:binding),
        config.fetch(:status_key) => config.fetch(:status),
        :dbsc_session_id => SecureRandom.uuid,
      )
      root.create_dbsc_credential!(
        secret_digest: SHA3::Digest::SHA3_384.digest(browser_secret), expires_at: 5.minutes.from_now,
      )
      grants = create_device_grants(config, root)
      sibling_root, sibling_device = create_sibling_device(config, root)
      sibling_grant = create_sibling_grant(config, sibling_root)
      original_refresh = root.rotate_refresh_token!
      host = ENV.fetch(config.fetch(:host_key))
      host! host
      get "/"
      session[:refresh_replay_marker] = "preexisting"
      cookies[AuthenticationCookieName.access] = "old-access-cookie"
      install_browser_cookie(AuthenticationCookieName.refresh, original_refresh, host)
      install_browser_cookie(AuthenticationCookieName.dbsc, browser_secret, host)

      post public_send(config.fetch(:route), as: :json)

      assert_response :ok
      replacement = config.fetch(:roots).find(root.device_session.reload.current_refresh_token_id)

      assert_not_equal root.id, replacement.id
      assert_predicate replacement, :active_status?
      assert_equal replacement.id, replacement.dbsc_credential.reload.token_id

      install_browser_cookie(AuthenticationCookieName.refresh, original_refresh, host)
      session[:refresh_replay_marker] = "preexisting"

      post public_send(config.fetch(:route), as: :json)

      assert_response :unauthorized
      assert_equal "invalid_refresh_token", response.parsed_body.fetch("error_code")
      assert_predicate root.reload, :revoked?
      assert_predicate replacement.reload, :revoked?
      assert_not root.device_session.reload.usable?
      grants.each { |grant| assert_predicate grant.reload, :revoked? }
      assert_predicate sibling_root.reload, :active_status?
      assert_predicate sibling_device.reload, :usable?
      assert_not_predicate sibling_grant.reload, :revoked?
      assert_nil session[:refresh_replay_marker]
      [AuthenticationCookieName.access, AuthenticationCookieName.refresh, AuthenticationCookieName.dbsc].each do |name|
        assert_predicate cookies[name], :blank?, "#{name} should be cleared after replay"
      end
    end
  end

  private

  def create_device_grants(config, root)
    root_foreign_key = (config.fetch(:type) == "client") ? :client_token_id : :operator_token_id
    client_ids = (config.fetch(:type) == "client") ? %w(core-app-jp warp-app-jp) : %w(core-org-jp warp-org-jp)
    client_ids.map do |client_id|
      config.fetch(:grants).create!(
        root_foreign_key => root.id,
        :device_session_id => root.device_session_id,
        :authentication_epoch => root.authentication_epoch,
        :oidc_client_id => client_id,
        :refresh_token_expires_at => 1.hour.from_now,
      )
    end
  end

  def create_sibling_device(config, root)
    device = config.fetch(:devices).create!(subject_public_id: root.subject_public_id)
    attributes = {
      subject_public_id: root.subject_public_id,
      device_session: device,
      authentication_epoch: root.authentication_epoch,
      discard_at: 1.day.from_now,
      purge_eligible_at: 2.days.from_now,
    }
    attributes[:authentication_context] = "normal" if config.fetch(:type) == "operator"
    sibling_root = config.fetch(:roots).create!(attributes)
    sibling_root.rotate_refresh_token!
    [sibling_root, device]
  end

  def create_sibling_grant(config, root)
    root_foreign_key = (config.fetch(:type) == "client") ? :client_token_id : :operator_token_id
    client_id = (config.fetch(:type) == "client") ? "core-app-jp" : "core-org-jp"
    config.fetch(:grants).create!(
      root_foreign_key => root.id,
      :device_session_id => root.device_session_id,
      :authentication_epoch => root.authentication_epoch,
      :oidc_client_id => client_id,
      :refresh_token_expires_at => 1.hour.from_now,
    )
  end

  def install_browser_cookie(name, value, host)
    cookies << Rack::Test::Cookie.new("#{name}=#{Rack::Utils.escape(value)}", URI.parse("https://#{host}/"))
  end
end
