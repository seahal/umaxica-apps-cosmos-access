# frozen_string_literal: true

require "test_helper"

class OutOfBandOpSessionRevocationAuthorizeTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  test "immediate authorize request observes an OP session revoked outside the browser" do
    host = ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    host! host
    https!
    client_id = "base-app-ww"
    client = OidcClientRegistry.find!(client_id)
    endpoint = OidcIssuer.pushed_authorization_request_endpoint("client")
    now = ClientToken.database_now
    root = ClientToken.create!(
      subject_public_id: PublicId.generate,
      authentication_epoch: 0,
      authentication_event_at: now - 90.seconds,
      established_authentication_method: "passkey",
      root_login_established_at: now,
      created_at: now,
    )
    root.rotate_refresh_token!
    access_token = SecurityJwtAuthAccessTokenCodec.encode(
      nil,
      host: OidcIssuer.host_for_resource_type("client"),
      resource_type: "client",
      subject: root.subject_public_id,
      session_public_id: root.device_session_record.public_id,
      oidc_jti: root.oidc_jti,
      expires_at: now + 5.minutes,
      acr: "aal2",
      amr: ["passkey"],
      auth_time: root.authentication_event_at,
      authentication_context: root.strict_authentication_context_value.to_s,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("client"),
    )
    browser = open_session
    browser.host!(host)
    browser.https!
    browser.cookies << Rack::Test::Cookie.new(
      "#{AuthenticationCookieName.access}=#{Rack::Utils.escape(access_token)}", URI.parse("https://#{host}/"),
    )
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    active_fields = {
      "client_id" => client_id,
      "client_assertion_type" => OidcClientAssertionJwt::ASSERTION_TYPE,
      "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      "response_type" => "code",
      "redirect_uri" => client.redirect_uris_by_realm.fetch("client").first,
      "scope" => "openid",
      "state" => SecureRandom.urlsafe_base64(32, padding: false),
      "nonce" => SecureRandom.urlsafe_base64(32, padding: false),
      "code_challenge" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
      "code_challenge_method" => "S256",
      "dpop_jkt" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
      "prompt" => "none",
    }
    initial_code_count = ClientOidcAuthorizationCode.count

    post "/oauth/par", params: active_fields

    assert_response :created
    browser.get(
      "/oauth/authorize",
      params: { client_id:, request_uri: response.parsed_body.fetch("request_uri") },
      headers: navigation,
    )

    assert_equal 303, browser.response.status
    first_destination = URI.parse(browser.response.location)
    browser.get(first_destination.request_uri, headers: navigation) if first_destination.path.end_with?("/bootstrap")

    assert_equal 303, browser.response.status
    active_callback = URI.parse(browser.response.location)
    active_result = URI.decode_www_form(active_callback.query).to_h

    assert_equal active_fields.fetch("redirect_uri"), active_callback.to_s.split("?", 2).first
    assert_match(/\A[A-Za-z0-9_-]{43}\z/, active_result.fetch("code"))
    assert_equal active_fields.fetch("state"), active_result.fetch("state")
    assert_equal initial_code_count + 1, ClientOidcAuthorizationCode.count

    revoked_fields = {
      "client_id" => client_id,
      "client_assertion_type" => OidcClientAssertionJwt::ASSERTION_TYPE,
      "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      "response_type" => "code",
      "redirect_uri" => client.redirect_uris_by_realm.fetch("client").first,
      "scope" => "openid",
      "state" => SecureRandom.urlsafe_base64(32, padding: false),
      "nonce" => SecureRandom.urlsafe_base64(32, padding: false),
      "code_challenge" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
      "code_challenge_method" => "S256",
      "dpop_jkt" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
      "prompt" => "none",
    }

    post "/oauth/par", params: revoked_fields

    assert_response :created
    request_uri = response.parsed_body.fetch("request_uri")
    code_count = ClientOidcAuthorizationCode.count

    # This server-side write is deliberately outside the browser's HTTP session.
    root.revoke!
    browser.get(
      "/oauth/authorize",
      params: { client_id:, request_uri: },
      headers: navigation,
    )

    assert_equal 303, browser.response.status
    destination = URI.parse(browser.response.location)
    browser.get(destination.request_uri, headers: navigation) if destination.path.end_with?("/bootstrap")

    assert_equal 303, browser.response.status
    callback = URI.parse(browser.response.location)
    result = URI.decode_www_form(callback.query).to_h

    assert_equal revoked_fields.fetch("redirect_uri"), callback.to_s.split("?", 2).first
    assert_equal "login_required", result.fetch("error")
    assert_equal revoked_fields.fetch("state"), result.fetch("state")
    assert_not result.key?("code")
    assert_equal code_count, ClientOidcAuthorizationCode.count
  end
end
