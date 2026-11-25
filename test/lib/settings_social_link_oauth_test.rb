# frozen_string_literal: true

require "test_helper"

class SettingsSocialLinkOauthTest < ActiveSupport::TestCase
  include OutboundHttpStub

  self.fixture_table_names = []

  test "an unsafe request without a form token never redeems admission" do
    origin = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = SettingsSocialLinkOauth.new(->(_env) { [404, {}, []] }, %w(fixture-client fixture-secret), [nil])
    previous = ApplicationController.allow_forgery_protection
    ApplicationController.allow_forgery_protection = true

    [origin, "https://another.example"].each do |posted_origin|
      env = Rack::MockRequest.env_for(
        "#{origin}/social/link_handoff", :method => "POST", "HTTP_ORIGIN" => posted_origin,
                                         "HTTP_SEC_FETCH_SITE" => "same-origin",
      )
      env["rack.session"] = {}

      SettingsSocialLinkAdmissionOperation.stub(:call, ->(**) { flunk("admission must remain untouched") }) do
        assert_equal 422, middleware.call(env).first
      end
    end
  ensure
    ApplicationController.allow_forgery_protection = previous
  end

  test "a disabled Access provider refuses the admitted trial before OAuth" do
    origin = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = SettingsSocialLinkOauth.new(->(_env) { [404, {}, []] }, %w(fixture-client fixture-secret), [nil])
    admission = SettingsSocialLinkAdmissionOperation::Admission.new(
      attempt_ref: "a" * 43, flow_id: "b" * 21, client_ref: "client", provider: "google",
      expires_at: 1.minute.from_now.change(usec: 0),
    )
    env = Rack::MockRequest.env_for("#{origin}/social/link_handoff", :method => "POST", "HTTP_ORIGIN" => origin)
    env["rack.session"] = {}
    csrf = Minitest::Mock.new
    csrf.expect(:verify_form!, nil, [env])
    destination = "#{JumpRtSurface.return_origin("BASE_APP")}/identity/social/completion"
    candidate = Minitest::Mock.new
    candidate.expect(:call, destination, [], admission:, outcome: "refused")
    Flipper.disable(:social_ceremony_app_google)
    OmniauthRailsCsrfVerifier.stub(:new, -> { csrf }) do
      SocialLinkHandoffVerifier.stub(:call, {}) do
        SettingsSocialLinkAdmissionOperation.stub(:call, admission) do
          SettingsSocialLinkCandidateOperation.stub(:call, ->(**args) { candidate.call(**args) }) do
            status, headers, = middleware.call(env)

            assert_equal 303, status
            assert_equal destination, headers.fetch("location")
            assert_nil headers["set-cookie"]
          end
        end
      end
    end

    assert_mock csrf
    assert_mock candidate
  end

  issuers = { "google" => "https://accounts.google.com", "apple" => "https://appleid.apple.com" }
  issuers.to_a.product([true, false]).each do |(provider, iss), valid_nonce|
    expected_outcome = valid_nonce ? "verified" : "refused"
    test "#{provider} submits #{expected_outcome} for its signed callback token" do
      origin = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
      apple_key = OpenSSL::PKey::EC.generate("prime256v1").to_pem
      middleware = SettingsSocialLinkOauth.new(
        ->(_env) { [404, {}, []] }, %w(fixture-client fixture-secret),
        ["fixture-client", "fixture-team", "fixture-key", apple_key],
      )
      initial_admission = SettingsSocialLinkAdmissionOperation::Admission.new(
        attempt_ref: "a" * 43, flow_id: "b" * 21, client_ref: "client", provider:,
        expires_at: 1.minute.from_now.change(usec: 0),
      )
      browser = SecureRandom.urlsafe_base64(32)
      state = SecureRandom.hex(24)
      nonce = SecureRandom.urlsafe_base64(32)
      verifier = SecureRandom.urlsafe_base64(32)
      cookie = callback_cookie(initial_admission, origin:, browser:, state:, nonce:, verifier:)
      SocialAuthCallbackStateStore.issue!(state:, provider:, intent: "settings_link")
      url = "#{origin}/social/#{provider}/callback?state=#{state}&code=fixture-code"
      env = Rack::MockRequest.env_for(url, "HTTP_COOKIE" => cookie)
      env["rack.session"] = { browser_flow_binding_secret: browser }
      key = OpenSSL::PKey::RSA.generate(2048)
      jwk = JWT::JWK.new(key.public_key, "provider-fixture")
      now = Time.current.to_i
      id_token = JWT.encode(
        { iss:,
          aud: "fixture-client",
          sub: "verified-provider-subject",
          iat: now,
          exp: now + 60,
          nonce: valid_nonce ? nonce : "different-nonce", },
        key, "RS256", kid: "provider-fixture",
      )
      stubs = provider_token_endpoints(provider, id_token, verifier, jwk)
      constructor = OAuth2::Client.method(:new)
      client_with_transport =
        lambda do |id, secret, options = {}|
          constructor.call(
            id, secret, options.merge(
              connection_build: lambda do |builder|
                builder.request(:url_encoded)
                builder.adapter(:test, stubs)
              end,
            ),
          )
        end
      destination = "#{JumpRtSurface.return_origin("BASE_APP")}/identity/social/completion"
      submit =
        lambda do |admission:, outcome:, principal: nil|
          assert_equal expected_outcome, outcome
          if valid_nonce
            assert_equal "verified-provider-subject", principal.subject
            assert_equal provider, principal.provider
          else
            assert_nil principal
          end

          assert_equal "b" * 21, admission.flow_id
          destination
        end
      stub_outbound_http(stubs) do
        with_apple_keys(provider, key) do
          OAuth2::Client.stub(:new, client_with_transport) do
            ExternalAuthentication::ProviderRegistry.stub(:audience, "fixture-client") do
              SettingsSocialLinkCandidateOperation.stub(:call, submit) do
                status, headers, = middleware.call(env)

                assert_equal 303, status
                assert_equal destination, headers.fetch("location")
              end
            end
          end
        end
      end
      stubs.verify_stubbed_calls
    ensure
      Rails.cache.delete(ExternalAuthenticationInfrastructureOmniauthGoogleOidcEnforcement::JWKS_CACHE_KEY)
    end
  end

  { "google" => "accounts.google.com", "apple" => "appleid.apple.com" }.each do |provider, host|
    test "#{provider} settings launch and cancellation use isolated one-time state" do
      origin = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
      apple_key = OpenSSL::PKey::EC.generate("prime256v1").to_pem
      middleware = SettingsSocialLinkOauth.new(
        ->(_env) { [404, {}, []] }, %w(fixture-client fixture-secret),
        ["fixture-client", "fixture-team", "fixture-key", apple_key],
      )
      browser = SecureRandom.urlsafe_base64(32)
      browser_session = { :browser_flow_binding_secret => browser, "omniauth.state" => "existing-login" }
      previous = OmniAuth.config.request_validation_phase
      OmniAuth.config.request_validation_phase = ->(_env) { }
      provider_flag = ExternalAuthentication::FlipperProviderAvailabilityAdapter::PROVIDER_FEATURE_NAMES.fetch(provider)
      Flipper.enable(provider_flag)
      deadline = 1.minute.from_now.change(usec: 0)
      tabs =
        %w(b c).map do |marker|
          admission = SettingsSocialLinkAdmissionOperation::Admission.new(
            attempt_ref: marker * 43, flow_id: marker * 21, client_ref: "client", provider:, expires_at: deadline,
          )
          state, cookie = start_tab(middleware, admission, origin:, browser_session:, host:)
          [admission, state, cookie]
        end

      assert_equal 2, tabs.map { |tab| tab.fetch(1) }.uniq.size
      assert_equal "existing-login", browser_session.fetch("omniauth.state")
      combined_cookies = tabs.map { |tab| tab.fetch(2) }.join("; ")
      first, last = tabs
      last_url = "#{origin}/social/#{provider}/callback?error=access_denied&state=#{last.fetch(1)}"
      other_browser = browser_session.merge(browser_flow_binding_secret: SecureRandom.urlsafe_base64(32))

      assert_equal 400, callback_response(middleware, last_url, combined_cookies, other_browser).first
      [last, first].each do |admission, state, _cookie|
        url = "#{origin}/social/#{provider}/callback?error=access_denied&state=#{state}"
        expected = "#{JumpRtSurface.return_origin("BASE_APP")}/identity/social/completion?flow_id=#{admission.flow_id}"
        candidate = Minitest::Mock.new
        candidate.expect(:call, expected, [], admission:, outcome: "cancelled")
        SettingsSocialLinkCandidateOperation.stub(:call, ->(**args) { candidate.call(**args) }) do
          status, headers, = callback_response(middleware, url, combined_cookies, browser_session)

          assert_equal 303, status
          assert_equal expected, headers.fetch("location")
          assert_equal 400, callback_response(middleware, url, combined_cookies, browser_session).first
        end

        assert_mock candidate
      end
    ensure
      Flipper.disable(provider_flag) if provider_flag
      OmniAuth.config.request_validation_phase = previous
    end
  end

  private

  def start_tab(middleware, admission, origin:, browser_session:, host:)
    env = Rack::MockRequest.env_for("#{origin}/social/link_handoff", :method => "POST", "HTTP_ORIGIN" => origin)
    env["rack.session"] = browser_session
    csrf = Minitest::Mock.new
    csrf.expect(:verify_form!, nil, [env])
    status, headers, =
      OmniauthRailsCsrfVerifier.stub(:new, -> { csrf }) do
        SocialLinkHandoffVerifier.stub(:call, {}) do
          SettingsSocialLinkAdmissionOperation.stub(:call, admission) { middleware.call(env) }
        end
      end

    assert_mock csrf
    assert_equal 303, status
    target = URI.parse(headers.fetch("location"))
    parameters = URI.decode_www_form(target.query).to_h
    state = parameters.fetch("state")
    cookie = headers.fetch("set-cookie").split(";", 2).first

    assert_equal host, target.host
    assert_equal "S256", parameters.fetch("code_challenge_method")
    assert_predicate parameters.fetch("nonce"), :present?
    assert_includes cookie, SettingsSocialLinkCallbackCookieValue.name(state)
    [state, cookie]
  end

  def callback_response(middleware, url, cookies, browser_session)
    env = Rack::MockRequest.env_for(url, "HTTP_COOKIE" => cookies)
    env["rack.session"] = browser_session
    middleware.call(env)
  end

  def callback_cookie(admission, origin:, browser:, state:, nonce:, verifier:)
    oauth = {
      "omniauth.state" => state,
      "omniauth.nonce" => nonce,
      "omniauth.oauth2" => { state => { "redirect_uri" => "#{origin}/social/#{admission.provider}/callback",
                                        "pkce_verifier" => verifier, } },
    }
    value = SettingsSocialLinkCallbackCookieValue.seal(
      state:, browser_binding: browser, expires_at: admission.expires_at,
      context: admission.to_h.stringify_keys.merge("expires_at" => admission.expires_at.iso8601, "oauth" => oauth),
    )
    "#{SettingsSocialLinkCallbackCookieValue.name(state)}=#{value}"
  end

  def with_apple_keys(provider, key, &)
    return yield unless provider == "apple"

    fetch =
      lambda do |url, kid:|
        assert_equal "https://appleid.apple.com/auth/keys", url
        assert_equal "provider-fixture", kid
        JSON::JWK.new(key.public_key)
      end
    JSON::JWK::Set::Fetcher.stub(:fetch, fetch, &)
  end

  def provider_token_endpoints(provider, id_token, verifier, jwk)
    Faraday::Adapter::Test::Stubs.new do |stub|
      if provider == "google"
        stub.get("https://www.googleapis.com/oauth2/v3/certs") do
          [200, { "Content-Type" => "application/json" }, JSON.generate(keys: [jwk.export])]
        end
        stub.post("https://www.googleapis.com/oauth2/v3/tokeninfo") do
          [200, { "Content-Type" => "application/json" }, JSON.generate(aud: "fixture-client")]
        end
      end
      stub.post((provider == "google") ? "/token" : "/auth/token") do |request|
        attributes = URI.decode_www_form(request.body).to_h

        assert_equal verifier, attributes.fetch("code_verifier")
        assert_equal "fixture-code", attributes.fetch("code")
        [200, { "Content-Type" => "application/json" }, JSON.generate(access_token: "fixture-token", id_token:)]
      end
    end
  end
end
