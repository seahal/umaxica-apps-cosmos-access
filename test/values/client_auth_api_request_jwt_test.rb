# frozen_string_literal: true

require "test_helper"

class ClientAuthApiRequestJwtTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "issues a PS256 request with an exact operation-specific claim set" do
    now = Time.current.change(usec: 0)
    request_id = SecureRandom.uuid
    jti = SecureRandom.uuid
    token = ClientAuthApiRequestJwt.issue(
      operation: "credential_commit",
      attributes: {
        credential_id: Base64.urlsafe_encode64("credential", padding: false),
        sub: "a" * 21,
        auth_time: now.to_i,
        user_verified: true,
        user_present: true,
        sign_count: 4,
      },
      now:,
      request_id:,
      jti:,
    )
    key_id = JitSecurityJwtRegistry.surface("AUTH_APP").id
    claims, = JWT.decode(
      token,
      JitSecurityJwtKeyring.public_key_for_active(key_id),
      true,
      algorithms: ["PS256"],
      verify_iss: true,
      iss: JumpRtSurface.issuer_origin("AUTH_APP"),
      verify_aud: true,
      aud: JumpRtSurface.return_origin("BASE_APP"),
      leeway: 0,
    )

    assert_equal "PS256", JitSecurityJwtRegistry.parse_header(token).fetch("alg")
    assert_equal "base-auth-api-request+jwt", JitSecurityJwtRegistry.parse_header(token).fetch("typ")
    expected_claims = %w(
      aud auth_time credential_id exp iat iss jti operation request_id sign_count sub user_present user_verified
    )

    assert_equal expected_claims, claims.keys.sort
    assert_equal request_id, claims.fetch("request_id")
    assert_equal jti, claims.fetch("jti")
    assert_equal now.to_i + 60, claims.fetch("exp")
  end

  test "signs App identity lookup requests with only the identifier attribute" do
    operation = "passkey_identity_lookup"
    attributes = { identifier: "person@example.test" }
    token = ClientAuthApiRequestJwt.issue(operation:, attributes:)
    claims, = JWT.decode(token, nil, false)

    assert_equal operation, claims.fetch("operation")
    assert_equal attributes.fetch(:identifier), claims.fetch("identifier")
    assert_raises(ArgumentError) { ClientAuthApiRequestJwt.issue(operation:, attributes:, realm: :org) }
  end

  test "settings cancellation admits only its own claim set" do
    attributes = { attempt_ref: "a" * 43, sub: "b" * 21, provider: "apple", outcome: "cancelled" }
    token = ClientAuthApiRequestJwt.issue(operation: "settings_social_link_candidate", attributes:)
    claims, = JWT.decode(token, nil, false)

    assert_equal "settings_social_link_candidate", claims.fetch("operation")
    assert_equal "cancelled", claims.fetch("outcome")
    assert_raises(ArgumentError) do
      ClientAuthApiRequestJwt.issue(
        operation: "settings_social_link_candidate", attributes: attributes.merge(provider_subject: "foreign"),
      )
    end
    assert_raises(ArgumentError) do
      ClientAuthApiRequestJwt.issue(
        operation: "settings_social_link_candidate", attributes: attributes.merge(outcome: "verified"),
      )
    end
  end

  test "rejects unsupported operations and extra or missing operation attributes before signing" do
    assert_raises(ArgumentError) do
      ClientAuthApiRequestJwt.issue(operation: "unknown", attributes: {})
    end
    assert_raises(ArgumentError) do
      ClientAuthApiRequestJwt.issue(operation: "credential_lookup", attributes: {})
    end
    assert_raises(ArgumentError) do
      ClientAuthApiRequestJwt.issue(
        operation: "credential_lookup", attributes: { credential_id: "credential", aud: "attacker" },
      )
    end
  end
end
