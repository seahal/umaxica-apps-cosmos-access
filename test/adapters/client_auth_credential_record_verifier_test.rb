# frozen_string_literal: true

require "test_helper"
require "support/webauthn_fake_client_helper"
require "jwt"

class ClientAuthCredentialRecordVerifierTest < ActiveSupport::TestCase
  include WebauthnFakeClientHelper

  self.fixture_table_names = []

  class Keyring
    def initialize(key)
      @key = key
    end

    def public_key_for(kid, issuer_id:)
      return unless kid == "auth-record-test" && issuer_id == JitSecurityJwtRegistry.surface("AUTH_APP").id

      @key
    end
  end

  setup do
    @credential = fake_credential_record_attrs(webauthn_fake_client)
    @key = OpenSSL::PKey::RSA.generate(3_072)
    @now = Time.current.change(usec: 0)
  end

  test "accepts a current PS256 record for a Base App passkey" do
    result = verify(signed_record)

    assert_predicate result, :verified?
    assert_equal "a" * 21, result.claims.fetch("sub")
    assert_equal "app", result.claims.fetch("realm")
    assert_equal @credential.fetch(:public_key), result.claims.fetch("public_key")
  end

  test "rejects another realm, extra claims, wrong audience and a future issue time" do
    tokens = [
      signed_record(attributes: { "realm" => "org" }),
      signed_record(attributes: { "scope" => "admin" }),
      signed_record(attributes: { "aud" => "https://attacker.invalid" }),
      signed_record(attributes: { "iat" => @now.to_i + 31 }),
    ]

    tokens.each { |token| assert_equal :invalid, verify(token).status }
  end

  test "rejects a record signed by an untrusted key or algorithm" do
    wrong_key = OpenSSL::PKey::RSA.generate(2_048)
    wrong_signature = signed_record(key: wrong_key)
    wrong_algorithm = signed_record(algorithm: "RS256")

    assert_equal :invalid, verify(wrong_signature).status
    assert_equal :invalid, verify(wrong_algorithm).status
  end

  private

  def verify(token)
    JitSecurityJwtKeyring.stub(:public_key_for, Keyring.new(@key).method(:public_key_for)) do
      ClientAuthCredentialRecordVerifier.new(token:, now: @now).call
    end
  end

  def signed_record(attributes: {}, key: @key, algorithm: "PS256")
    claims = {
      "iss" => JumpRtSurface.issuer_origin("AUTH_APP"),
      "aud" => JumpRtSurface.return_origin("BASE_APP"),
      "iat" => @now.to_i,
      "sub" => "a" * 21,
      "realm" => "app",
      "credential_id" => @credential.fetch(:webauthn_id),
      "public_key" => Base64.urlsafe_encode64(@credential.fetch(:public_key), padding: false),
      "user_handle" => Base64.urlsafe_encode64("user-handle", padding: false),
      "backup_eligible" => true,
      "sign_count" => 0,
      "version" => 1,
    }.merge(attributes)
    JWT.encode(
      claims,
      key,
      algorithm,
      { "typ" => ClientAuthCredentialRecordVerifier::TOKEN_TYPE, "kid" => "auth-record-test" },
    )
  end
end
