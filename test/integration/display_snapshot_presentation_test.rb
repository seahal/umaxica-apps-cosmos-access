# frozen_string_literal: true

require "test_helper"

class DisplaySnapshotPresentationTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  JWKS = "https://www.umaxica.app/.well-known/jwks.json"
  SNAPSHOT_TYPE = "umaxica-display-snapshot+jwt"

  setup do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    @key = OpenSSL::PKey::RSA.generate(3072)
    @kid = "governance-test-kid"
  end

  test "registration pages render the verified presentation without local snapshot key configuration" do
    stubs = Faraday::Adapter::Test::Stubs.new { |http| http.get(JWKS) { jwks_response } }
    travel_to Time.current.change(usec: 0) do
      install_snapshot
      stub_outbound_http(stubs) do
        %w(email totp passkey).each do |method|
          get_registration(method)

          assert_response :success
          assert_select "html[lang=en][data-theme=dark]", count: 1
        end
      end
    end
    stubs.verify_stubbed_calls
  end

  test "an unknown kid refetches once and defaults on passkey enrollment" do
    fetches = 0
    stubs =
      Faraday::Adapter::Test::Stubs.new do |http|
        http.get(JWKS) do
          fetches += 1
          jwks_response
        end
      end
    install_snapshot(kid: "unknown-governance-kid")
    assert_fallback("BaseRelyingPartyJwksClient::UnknownKid") do
      stub_outbound_http(stubs) { get_registration("passkey") }
    end
    assert_equal 2, fetches
  end

  test "unavailable JWKS defaults and keeps passkey enrollment available" do
    stubs = Faraday::Adapter::Test::Stubs.new { |http| http.get(JWKS) { [503, {}, ""] } }
    install_snapshot
    assert_fallback("BaseRelyingPartyJwksClient::JwksUnavailable") do
      stub_outbound_http(stubs) { get_registration("passkey") }
    end
  end

  test "invalid algorithm issuer audience realm and lifetime default without fetching JWKS" do
    travel_to Time.current.change(usec: 0) do
      now = Time.current.to_i
      [
        { algorithm: "RS256" }, { realm: "org" }, { issuer: "https://www.umaxica.org" }, { audience: "wrong" },
        { issued: now - 301 }, { issued: now - 300 }, { lifetime: 301 },
      ].each do |changes|
        install_snapshot(**changes)
        assert_fallback("DisplaySnapshotCodec::InvalidSnapshot") { get_registration("passkey") }
      end
    end
  end

  test "other token types signed by the shared key cannot supply a snapshot" do
    %w(
      JWT at+jwt umaxica-base-api+jwt umaxica-oidc-state+jwt umaxica-preference+jwt
      oidc-client-assertion+jwt registration-answer+jwt base-auth-api-response+jwt
      settings-social-link-challenge+jwt settings-social-link-handoff+jwt
      passkey-ceremony-grant+jwt passkey-ceremony-result+jwt social-ceremony-grant+jwt
      step-up-ceremony-grant+jwt step-up-ceremony-result+jwt dpop+jwt
    ).each do |type|
      install_snapshot(type:)
      assert_fallback("DisplaySnapshotCodec::InvalidSnapshot") { get_registration("passkey") }
    end
  end

  test "a signed snapshot is rejected by the Base response and handoff verifiers" do
    token = install_snapshot
    response = ClientAuthApiResponseVerifier.new(token:, operation: "first_email_verify", request_id: SecureRandom.uuid)

    assert_equal "header", response.call.reason
    assert_raises(BaseAppEmailRegistrationAnswerVerifier::Invalid) do
      BaseAppEmailRegistrationAnswerVerifier.new.verify_start_answer(token:, ceremony: SecureRandom.urlsafe_base64(32))
    end
    no_key_lookup = ->(*) { flunk("unexpected key lookup") }
    assert_raises(SocialLinkStartMessageValue::Invalid) do
      SocialLinkStartMessageValue.verify(
        token, type: SocialLinkStartMessageValue::HANDOFF_TYPE, issuer: "https://www.umaxica.app",
               audience: "urn:umaxica:display-snapshot-reader:app", key_lookup: no_key_lookup,
      )
    end
    assert_not SecurityJwtJumpRtTokenCodec.valid_header?(JitSecurityJwtKeyring.parse_header(token))
  end

  test "ceremony grant and result decoders reject a snapshot header" do
    token = install_snapshot
    claims, = JWT.decode(token, nil, false)
    # Route to the App profile, so these checks reach the protected type gate.
    routed = JWT.encode(claims.merge("surface" => "app"), @key, "PS256", { typ: SNAPSHOT_TYPE, kid: @kid })
    decoders = {
      IdentityPasskeyCeremonyContract::Error => [IdentityPasskeyCeremonyGrant, IdentityPasskeyCeremonyResult],
      IdentitySocialCeremonyContract::Error => [IdentitySocialCeremonyGrant],
      IdentityStepUpCeremonyContract::Error => [IdentityStepUpCeremonyGrant, IdentityStepUpCeremonyResult],
    }
    decoders.each do |error, codecs|
      codecs.each do |codec|
        assert_raises(error) { codec.decode(routed, issuer_id: "surface:BASE_APP") }
      end
    end
  end

  private

  def get_registration(method)
    headers = { "Accept" => "text/html", "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    params = { attempt_ref: SecureRandom.urlsafe_base64(32), ri: "jp" }
    get("/verification/registration/#{method}/new", params:, headers:)
  end

  def install_snapshot(kid: @kid, type: SNAPSHOT_TYPE, algorithm: "PS256", realm: "app", issued: Time.current.to_i,
                       lifetime: 300, issuer: "https://www.umaxica.#{realm}",
                       audience: "urn:umaxica:display-snapshot-reader:#{realm}")
    claims = {
      v: 1,
      realm:,
      iss: issuer,
      aud: audience,
      iat: issued,
      exp: issued + lifetime,
      display: { language: "en",
                 theme: "dark", },
    }
    cookies["__Secure-display-snapshot"] = JWT.encode(claims, @key, algorithm, { typ: type, kid: })
  end

  def jwks_response
    [200, {}, { keys: [JitSecurityJwtJwk.export_public(@key, kid: @kid)] }.to_json]
  end

  def assert_fallback(reason)
    events = []
    Rails.logger.stub(:warn, ->(message) { events << message }) { yield }

    assert_response :success
    assert_select "html[lang=ja][data-theme=system]", count: 1
    payloads =
      events.filter_map do |message|
        JSON.parse(message) if message.include?("display_snapshot.verification_fallback")
      end

    assert_includes payloads.map { |event| event.fetch("data") }, { "reason" => reason }
  end
end
