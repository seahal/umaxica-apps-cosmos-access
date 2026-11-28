# frozen_string_literal: true

require "application_system_test_case"
require "puma"
require "puma/minissl"

class VisaAppCrossSiteLogoutTest < ApplicationSystemTestCase
  self.fixture_table_names = %w(client_tokens client_device_sessions)

  RP_ENTRY = "https://logout-rp.example.test/start"

  VISA_HOST = Rails.configuration.x.boot_config.fetch(:hosts).visa_service.host
  setup do
    controllers = [Visa::App::Oidc::LogoutsController, Visa::App::Oidc::Logouts::ConfirmationsController]
    @previous_forgery_protection = controllers.index_with(&:allow_forgery_protection)
    controllers.each { |controller| controller.allow_forgery_protection = true }
  end

  teardown do
    @visa_server&.stop(true)
    @previous_forgery_protection.each do |controller, enabled|
      controller.allow_forgery_protection = enabled
    end
  end

  %i(matching foreign no_hint_signed_in no_hint_signed_out).each do |scenario|
    test "cross-site RP logout at the Visa confirmation boundary (#{scenario})" do
      root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
      other = ClientToken.create!(
        subject_public_id: root.subject_public_id, authentication_epoch: root.authentication_epoch,
        user_token_kind_id: ClientTokenKind::BROWSER_WEB,
        device_session: ClientDeviceSession.create!(subject_public_id: root.subject_public_id),
      )
      client = OidcClientRegistry.find!("core-app-jp")
      return_uri = URI.parse(client.post_logout_redirect_uris.first)
      state = SecureRandom.urlsafe_base64(32)
      fields = { client_id: client.client_id, post_logout_redirect_uri: return_uri.to_s, state:, ri: "jp" }
      fields[:id_token_hint] = create_hint(root, client) if scenario == :matching
      fields[:id_token_hint] = create_hint(other, client) if scenario == :foreign
      signed_in = scenario != :no_hint_signed_out
      observed = {}
      port = start_tls_server(fields:, return_uri:, observed:)
      visa = "https://#{VISA_HOST}:#{port}"
      stops = OpAppAuthorityStop.count

      with_browser(port:, return_uri:) do |browser|
        install_browser_credential(browser, root, visa) if signed_in
        browser.goto(RP_ENTRY)
        entry =
          browser.expect_response(->(response) { URI.parse(response.url).path == "/oidc/logout" }) do
            browser.locator("#start-logout").click
          end

        assert_equal 200, entry.status
        assert_equal 1,
                     browser.locator("form[action^='/oidc/logout/confirmation'] input[name='authenticity_token']").count
        assert_equal ["cross-site", false], observed.fetch(:entry)
        assert_equal stops, OpAppAuthorityStop.count
        assert_not_predicate root.reload, :revoked?
        assert_not_predicate other.reload, :revoked?

        confirmation =
          browser.expect_response(
            ->(response) {
              URI.parse(response.url).path == "/oidc/logout/confirmation"
            },
          ) do
            browser.locator("form[action^='/oidc/logout/confirmation'] input[type='submit']").click
          end

        assert_equal ["same-origin", signed_in], observed.fetch(:confirmation)
        assert_not_predicate other.reload, :revoked?
        if scenario == :foreign
          assert_equal 403, confirmation.status
          assert_not_predicate root.reload, :revoked?
          assert_equal stops, OpAppAuthorityStop.count
        else
          assert_equal 303, confirmation.status
          assert_equal signed_in, root.reload.revoked?
          assert_equal stops + (signed_in ? 1 : 0), OpAppAuthorityStop.count
          browser.wait_for_url("#{return_uri.origin}#{return_uri.path}**")

          assert_rp_return(URI.parse(browser.url), return_uri, state)
        end
      end
    end
  end

  private

  def with_browser(port:, return_uri:)
    names = [VISA_HOST, URI.parse(RP_ENTRY).host, return_uri.host].uniq
    rules = names.map { |host| "MAP #{host} 127.0.0.1:#{port}" }
    rules << "MAP * ~NOTFOUND"
    launch_options = { headless: true, args: ["--no-proxy-server", "--host-resolver-rules=#{rules.join(", ")}"] }
    executable = ENV["PLAYWRIGHT_CHROMIUM_EXECUTABLE"]
    unless executable.nil?
      launch_options[:executablePath] = executable
      launch_options[:chromiumSandbox] = true
    end

    Playwright.create(playwright_cli_executable_path: ENV.fetch("PLAYWRIGHT_CLI_EXECUTABLE_PATH")) do |playwright|
      playwright.chromium.launch(**launch_options) do |chromium|
        browser = chromium.new_page(ignoreHTTPSErrors: true)
        browser.set_default_timeout(10_000)
        browser.set_default_navigation_timeout(10_000)
        yield browser
      end
    end
  end

  def install_browser_credential(browser, root, visa)
    browser.context.add_cookies(
      [{ name: AuthenticationCookieName.access,
         value: access_credential(root),
         url: "#{visa}/",
         sameSite: "Strict",
         secure: true,
         httpOnly: true, }],
    )
  end

  def start_tls_server(fields:, return_uri:, observed:)
    app =
      lambda do |env|
        request = Rack::Request.new(env)
        case request.host
        when VISA_HOST
          record_visa_request(request, observed)
          Rails.application.call(env)
        when URI.parse(RP_ENTRY).host
          link = ERB::Util.html_escape("https://#{VISA_HOST}:#{@visa_port}/oidc/logout?#{fields.to_query}")
          [200, { "content-type" => "text/html" }, [%(<a id="start-logout" href="#{link}">Continue</a>)]]
        when return_uri.host
          [200, { "content-type" => "text/html" }, ["<!doctype html><title>RP return</title>"]]
        else
          [404, {}, []]
        end
      end
    @visa_server = Puma::Server.new(app)
    listener = @visa_server.add_ssl_listener("127.0.0.1", 0, tls_context)
    @visa_port = listener.addr[1]
    @visa_server.run
    @visa_port
  end

  def record_visa_request(request, observed)
    return unless %w(/oidc/logout /oidc/logout/confirmation).include?(request.path)

    cookie_visible = request.cookies.key?(AuthenticationCookieName.access)
    boundary = request.path.end_with?("/confirmation") ? :confirmation : :entry
    observed[boundary] = [request.get_header("HTTP_SEC_FETCH_SITE"), cookie_visible]
  end

  def tls_context
    key = OpenSSL::PKey::RSA.new(2048)
    certificate = OpenSSL::X509::Certificate.new
    certificate.version = 2
    certificate.serial = 1
    certificate.subject = OpenSSL::X509::Name.new([["CN", VISA_HOST]])
    certificate.issuer = certificate.subject
    certificate.public_key = key.public_key
    certificate.not_before = 1.minute.ago
    certificate.not_after = 10.minutes.from_now
    certificate.sign(key, OpenSSL::Digest.new("SHA256"))
    Puma::MiniSSL::Context.new.tap do |context|
      context.key_pem = key.to_pem
      context.cert_pem = certificate.to_pem
    end
  end

  def assert_rp_return(actual, return_uri, state)
    query = Rack::Utils.parse_query(actual.query)

    assert_equal state, query.delete("state")
    actual.query = query.to_query.presence

    assert_equal return_uri.to_s, actual.to_s
  end

  def create_hint(root, client)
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

  def access_credential(root)
    claims = AuthorizationTokenClaims.build(
      resource: nil, resource_type: "client", subject: root.subject_public_id, issued_at: Time.current,
      access_token_ttl: 2.minutes, session_public_id: root.device_session_record.public_id,
      oidc_jti: root.oidc_jti, authentication_context: root.strict_authentication_context_value.to_s,
    )
    JitSecurityJwtKeyring.encode(
      claims, typ: SecurityJwtAuthAccessTokenCodec::TOKEN_TYPE,
              issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
    )
  end
end
