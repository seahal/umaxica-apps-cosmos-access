# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class SocialLinkHandoffVerifierTest < ActiveSupport::TestCase
  test "opens a signed handoff only for the initiating Access browser and before the deadline" do
    recipient = OpenSSL::PKey::RSA.generate(3072)
    signer = OpenSSL::PKey::RSA.generate(2048)
    jwks_client = Minitest::Mock.new
    4.times { jwks_client.expect(:public_key_for, signer.public_key, [], kid: "base-app-test") }
    browser = SecureRandom.urlsafe_base64(32)
    now = Time.current.change(usec: 0)
    claims = {
      "iss" => JumpRtSurface.return_origin("BASE_APP"),
      "aud" => JumpRtSurface.issuer_origin("AUTH_APP"),
      "iat" => now.to_i,
      "exp" => now.to_i + 60,
      "flow_id" => "a" * 21,
      "flow_version" => 0,
      "challenge_id" => SecureRandom.urlsafe_base64(32),
      "access_browser_digest" => SocialLinkAccessBrowserValue.digest(browser),
      "attempt_ref" => SecureRandom.urlsafe_base64(32),
    }
    signed = JWT.encode(
      claims, signer, "PS256", kid: "base-app-test", typ: SocialLinkStartMessageValue::HANDOFF_TYPE,
    )
    envelope = SocialLinkHandoffEnvelopeValue.seal(signed, recipient: recipient.public_key)

    travel_to(now + 59.seconds) do
      assert_equal claims, SocialLinkHandoffVerifier.call(envelope:, browser_binding: browser, recipient:, jwks_client:)
      assert_raises(SocialLinkStartMessageValue::Invalid) do
        SocialLinkHandoffVerifier.call(
          envelope:, browser_binding: SecureRandom.urlsafe_base64(32), recipient:, jwks_client:,
        )
      end
    end
    [60, 61].each do |seconds|
      travel_to(now + seconds.seconds) do
        assert_raises(SocialLinkStartMessageValue::Invalid) do
          SocialLinkHandoffVerifier.call(envelope:, browser_binding: browser, recipient:, jwks_client:)
        end
      end
    end

    assert_mock jwks_client
  end
end
