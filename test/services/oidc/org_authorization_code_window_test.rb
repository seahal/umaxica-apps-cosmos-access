# frozen_string_literal: true

require "test_helper"

class OrgAuthorizationCodeWindowTest < ActiveSupport::TestCase
  test "an authorization code issued at the database decision time is redeemable" do
    decision_time = OperatorOidcAuthorizationTransaction.database_now
    result = redeem_with_window(
      issued_at: decision_time, expires_at: decision_time + 30.seconds, decision_time:,
    )

    assert_predicate result, :success?, result.error_description
  end

  test "an authorization code issued after the database decision time is rejected" do
    decision_time = OperatorOidcAuthorizationTransaction.database_now
    result = redeem_with_window(
      issued_at: decision_time + 1.second, expires_at: decision_time + 30.seconds, decision_time:,
    )

    assert_equal "invalid_grant", result.error
  end

  test "an authorization code expiring at the database decision time is rejected" do
    decision_time = OperatorOidcAuthorizationTransaction.database_now
    result = redeem_with_window(
      issued_at: decision_time - 1.second, expires_at: decision_time, decision_time:,
    )

    assert_equal "invalid_grant", result.error
  end

  test "an authorization code expiring after the database decision time is redeemable" do
    decision_time = OperatorOidcAuthorizationTransaction.database_now
    result = redeem_with_window(
      issued_at: decision_time - 1.second, expires_at: decision_time + 1.second, decision_time:,
    )

    assert_predicate result, :success?, result.error_description
  end

  private

  def redeem_with_window(issued_at:, expires_at:, decision_time:)
    client = OidcClientRegistry.find!("base-org-ww")
    endpoint = OidcIssuer.token_endpoint("operator")
    private_key = OpenSSL::PKey::RSA.generate(3072)
    jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = SecureRandom.urlsafe_base64(32)
    code = SecureRandom.urlsafe_base64(32)
    redirect_uri = client.redirect_uris.find { |uri| URI.parse(uri).path == "/oidc/callback" }
    transaction = create_finalized_transaction(redirect_uri:, verifier:, code:, thumbprint:)
    code_row = OperatorOidcAuthorizationCode.find_by!(transaction_id: transaction.id)
    code_row.update!(issued_at:, expires_at:)
    nonce = DpopNonceService.generate(
      resource_type: "operator", jkt: thumbprint, htm: "POST", htu: endpoint,
    )
    fields = {
      code:,
      redirect_uri:,
      client_id: client.client_id,
      code_verifier: verifier,
      client:,
      token_endpoint_uri: endpoint,
      request_method: "POST",
      expected_resource_type: "operator",
    }
    proof = make_proof(private_key, jwk, endpoint, nonce:)

    OperatorOidcAuthorizationTransaction.stub(:database_now, decision_time) do
      OidcAuthorizationCodeRedemptionService.call(**fields, dpop_proof: proof)
    end
  end

  def create_finalized_transaction(redirect_uri:, verifier:, code:, thumbprint:)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "org", intent: "sign_in", params: {
        client_id: "base-org-ww",
        redirect_uri:,
        response_type: "code",
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: challenge,
        code_challenge_method: "S256",
      },
    ).transaction
    OperatorOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("operator"), realm: "org",
      dpop_jkt: thumbprint, prompt: "omitted", max_age: -1, browser_digest: SecureRandom.random_bytes(32),
    )
    now = OperatorToken.database_now
    root = OperatorToken.create!(
      subject_public_id: PublicId.generate, authentication_epoch: 0,
      authentication_event_at: now, established_authentication_method: "passkey",
      root_login_established_at: now,
    )
    transaction.register_authentication!(
      actor_ref: root.subject_public_id, session_ref: SecureRandom.hex(32), auth_method: "webauthn", acr: "aal2",
      authentication_event_at: root.authentication_event_at,
    )
    transaction.finalize_base! do |locked, decision_time|
      OperatorOidcAuthorizationCode.create!(
        transaction_id: locked.id, code_digest: Digest::SHA256.digest(code),
        issued_at: decision_time, expires_at: decision_time + 30.seconds,
      )
      { status: :success, browser_session_ref: root.public_id }
    end
    transaction.reload
  end

  def make_proof(key, jwk, endpoint, nonce: nil)
    claims = { htm: "POST", htu: endpoint, iat: Time.current.to_i, jti: SecureRandom.uuid }
    claims[:nonce] = nonce if nonce
    JWT.encode(claims, key, "PS256", { typ: "dpop+jwt", jwk: })
  end
end
