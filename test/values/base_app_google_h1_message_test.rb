# frozen_string_literal: true

require "test_helper"

class BaseAppGoogleH1MessageTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "encrypts and signs the Google registration claims without including email" do
    now = Time.current
    principal = ExternalAuthentication::VerifiedPrincipal.new(
      provider: "google", subject: "fixture-google-subject", issuer: "https://accounts.google.com",
      audience: "fixture.apps.googleusercontent.com", verified_at: now, verification_authority: "test",
    )
    key = OpenSSL::PKey::RSA.generate(3072)
    message =
      BaseAppH3DevelopmentKeys.stub(:h1_recipient_public_key, key.public_key) do
        BaseAppEmailH1Message.issue_google(principal:, birthdate: Date.new(1990, 1, 1), ceremony: "c" * 43, now:)
      end
    envelope = message.fetch(:h)
    protected, _, signature = message.fetch(:s).split(".", -1)
    input = "#{protected}.#{Base64.urlsafe_encode64(envelope, padding: false)}"
    issuer = JitSecurityJwtRegistry.surface("AUTH_APP").id
    signing_key = JitSecurityJwtKeyring.public_key_for_active(issuer)

    assert signing_key.verify_pss(
      "SHA256", Base64.urlsafe_decode64(signature), input, salt_length: :digest,
                                                           mgf1_hash: "SHA256",
    )
    claims = decrypt_claims(envelope, key)

    assert_equal "google", claims.fetch("mth")
    assert_equal principal.subject, claims.fetch("idf")
    assert_equal principal.issuer, claims.fetch("piss")
    assert_equal principal.audience, claims.fetch("paud")
    assert_equal now.to_i, claims.fetch("prf")
    assert_not claims.key?("email")
  end

  private

  def decrypt_claims(envelope, key)
    header, *segments = envelope.split(".")
    wrapped, nonce, ciphertext, tag = segments.map { |segment| Base64.urlsafe_decode64(segment) }
    cipher = OpenSSL::Cipher.new("aes-256-gcm").decrypt
    cipher.key = key.decrypt(wrapped, BaseAppH3Envelope::OAEP)
    cipher.iv = nonce
    cipher.auth_tag = tag
    cipher.auth_data = header
    JSON.parse(cipher.update(ciphertext) + cipher.final)
  end
end
