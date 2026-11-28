# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

class Auth::RouteNamingTest < ActionDispatch::IntegrationTest
  BOOT_HOSTS = Rails.configuration.x.boot_config.fetch(:hosts)
  SURFACES = {
    app: BOOT_HOSTS.auth_service.host,
    org: BOOT_HOSTS.auth_staff.host,
  }.freeze

  test "sign entry helpers use explicit lifecycle resources" do
    assert_equal "/sign/up", auth_app_sign_up_path
    assert_equal "/sign/in", auth_app_sign_in_path
  end

  test "retired device sign-in path is not recognized" do
    assert_unrecognized(:app, "/sign/in/device", :get)
  end

  test "Auth does not expose an RP sign-out relay" do
    helpers = Rails.application.routes.url_helpers

    assert_not_respond_to helpers, :auth_app_sign_out_path
    assert_not_respond_to helpers, :new_auth_app_sign_out_path
    assert_not_respond_to helpers, :edit_auth_app_sign_out_path
    assert_not_respond_to helpers, :auth_org_sign_out_path
    assert_not_respond_to helpers, :new_auth_org_sign_out_path
    assert_not_respond_to helpers, :edit_auth_org_sign_out_path
  end

  test "top-level sign entry routes resolve conventionally on the account sign surfaces" do
    assert_recognizes_sign_route(:app, "/sign/up", :get, "auth/app/sign/ups", "show")
    assert_recognizes_sign_route(:app, "/sign/in", :get, "auth/app/sign/ins", "show")
    assert_recognizes_sign_route(:org, "/sign/up", :get, "auth/org/unavailable_ceremonies", "show")
    assert_recognizes_sign_route(:org, "/sign/in", :get, "auth/org/sign/in/passkeys", "show")

    SURFACES.each_key do |surface|
      assert_unrecognized(surface, "/sign/up", :post)
      assert_unrecognized(surface, "/sign/in", :post)
      assert_unrecognized(surface, "/sign/up/entrance", :get)
      assert_unrecognized(surface, "/sign/in/entrance", :get)
      assert_unrecognized(surface, "/sign/out/new", :get)
      assert_unrecognized(surface, "/sign/out/edit", :get)
      assert_unrecognized(surface, "/sign/out/complete", :get)
      assert_unrecognized(surface, "/sign/out", :post)
      assert_unrecognized(surface, "/sign/out", :delete)
      assert_unrecognized(surface, "/signed-out", :get)
      assert_unrecognized(surface, "/oidc/backchannel/logout", :post)
      assert_unrecognized(surface, "/oidc/authorization", :get)
      assert_unrecognized(surface, "/oidc/callback", :get)
      assert_unrecognized(surface, "/oidc/frontchannel_logout", :get)
      assert_unrecognized(surface, "/oidc/logout", :get)
      assert_unrecognized(surface, "/oidc/logout", :post)
      assert_unrecognized(surface, "/sign/out/confirmation", :get)
      assert_unrecognized(surface, "/sign/out/attempt", :post)
      assert_unrecognized(surface, "/sign/out/completion", :get)
    end
  end

  test "sign-in requirements routes refuse ceremonies while the old check and checkpoint routes are absent" do
    assert_recognizes_sign_route(:app, "/sign/in/requirements", :get, "auth/app/unavailable_ceremonies", "show")
    assert_recognizes_sign_route(:org, "/sign/in/requirements", :get, "auth/org/unavailable_ceremonies", "show")

    SURFACES.each_key do |surface|
      assert_unrecognized(surface, "/sign/in/requirements", :patch)
      assert_unrecognized(surface, "/sign/in/requirements", :delete)
      assert_unrecognized(surface, "/sign/in/check", :get)
      assert_unrecognized(surface, "/sign/in/checkpoint", :get)
      assert_unrecognized(surface, "/sign/in/checkpoint", :patch)
      assert_unrecognized(surface, "/sign/in/checkpoint", :delete)
    end
  end

  test "cross-provider social routes remain absent from sign authority surfaces" do
    assert_unrecognized(:app, "/social/entra/connection", :get)
    assert_unrecognized(:org, "/social/google/connection", :get)
  end

  test "preference routes are not exposed on sign" do
    assert_unrecognized(:app, "/preference/language/edit", :get)
  end

  test "app Secret has a new form and create action while other surfaces have neither" do
    host = SURFACES.fetch(:app)
    { get: ["/sign/in/secret/new", "new"], post: ["/sign/in/secret", "create"] }.each do |verb, (path, action)|
      route = Rails.application.routes.recognize_path("http://#{host}#{path}", method: verb)

      assert_equal "auth/app/sign/in/secrets", route.fetch(:controller)
      assert_equal action, route.fetch(:action)
    end
    assert_equal "/sign/in/secret/new", new_auth_app_sign_in_secret_path
    SURFACES.each do |surface, hostname|
      [[:get, "/sign/in/secret"], [:get, "/sign/in/secret_credential/new"],
       [:post, "/sign/in/secret_credential"],].each do |verb, path|
        assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path("http://#{hostname}#{path}", method: verb) }
      end
      next if surface == :app

      [[:get, "/sign/in/secret/new"], [:post, "/sign/in/secret"]].each do |verb, path|
        assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path("http://#{hostname}#{path}", method: verb) }
      end
    end
  end

  test "auth app settings keeps only TOTP and provider ceremony settings" do
    helper_names = Rails.application.routes.named_routes.helper_names.map(&:to_s)

    %w(
      auth_app_settings
      auth_app_settings_totp
      auth_app_settings_apple
      auth_app_settings_google
    ).each do |prefix|
      assert helper_names.any? { |name| name.start_with?(prefix) }, "#{prefix} must remain"
    end

    %w(auth_app_settings_passkey auth_app_settings_passkeys).each do |prefix|
      assert helper_names.none? { |name| name.start_with?(prefix) }, "#{prefix} must be retired"
    end

    %w(
      auth_app_settings_email
      auth_app_settings_telephone
      auth_app_settings_birthdate
      auth_app_settings_secret
      auth_app_settings_session
      auth_app_settings_revocation
      auth_app_settings_activity
      auth_app_settings_withdrawal
      auth_app_settings_mfa
    ).each do |prefix|
      assert helper_names.none? { |name| name.start_with?(prefix) }, "#{prefix} must not exist"
    end
  end

  test "auth org identity settings routes remain unavailable" do
    helper_names = Rails.application.routes.named_routes.helper_names.map(&:to_s)

    assert helper_names.none? { |name| name.start_with?("auth_org_settings") }

    %w(
      auth_org_settings_passkey
      auth_org_settings_passkeys
      auth_org_settings_totp
      auth_org_settings_google
      auth_org_settings_apple
      auth_org_settings_email
      auth_org_settings_telephone
      auth_org_settings_birthdate
      auth_org_settings_secret
      auth_org_settings_session
      auth_org_settings_revocation
      auth_org_settings_activity
      auth_org_settings_withdrawal
      auth_org_settings_mfa
      auth_org_settings_operator_lifecycle_request
    ).each do |prefix|
      assert helper_names.none? { |name| name.start_with?(prefix) }, "#{prefix} must not exist"
    end
  end

  test "retired auth settings paths are not routable" do
    {
      app: %w(/settings/emails /settings/telephones /settings/birthdate /settings/secret_credentials
              /settings/sessions /settings/revocations/all /settings/activities /settings/withdrawal
              /settings/mfa/challenge /settings/mfa/reset /settings/passkeys /settings/totps),
      org: %w(/settings/emails /settings/telephones /settings/birthdate /settings/secret_credentials
              /settings/sessions /settings/revocations/all /settings/activities /settings/withdrawal
              /settings/mfa/challenge /settings/operator_lifecycle_requests /settings/passkeys),
    }.each do |surface, paths|
      paths.each { |path| assert_unrecognized(surface, path, :get) }
    end
  end

  test "route source excludes sign routing compatibility patterns" do
    source = Rails.root.join("config/routes/auth.rb").read

    forbidden = [
      "safe_sign_state_" + "redirect",
      'scope path: "' + 'sign"',
      "resource :up, only: :show",
      "resource :in, only: :show",
      "resource :out, only: %i(new edit create destroy)",
      'controller: "' + 'sign_ins"',
      'controller: "' + 'sign_outs"',
      'controller: "' + 'checkpoints"',
      "defaults: { preference_" + "screen:",
      "param: :" + "provider",
      'module: "' + 'settings/mfa"',
      "post :" + "continue",
      "post :" + "resend",
    ]

    forbidden.each do |pattern|
      assert_not_includes source, pattern, pattern
    end

    assert_includes source, "scope(module: :auth, as: :auth)"
    assert_includes source, "constraints("
    assert_includes source, "namespace(:social)"
    assert_not_includes source, "namespace(:oidc)"
  end

  private

  def assert_recognizes_sign_route(surface, path, method, controller, action)
    host = SURFACES.fetch(surface)
    route = Rails.application.routes.recognize_path("http://#{host}#{path}", method: method)

    assert_equal controller, route.fetch(:controller)
    assert_equal action, route.fetch(:action)
  end

  def assert_unrecognized(surface, path, method)
    host = SURFACES.fetch(surface)
    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("http://#{host}#{path}", method: method)
    end
  end
end
