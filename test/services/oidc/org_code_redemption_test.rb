# frozen_string_literal: true

require "test_helper"

class OrgCodeRedemptionTest < ActiveSupport::TestCase
  test "an authenticated Org code issues a single Org grant bound to its proof and PKCE verifier" do
    client = OidcClientRegistry.find!("base-org-ww")
    endpoint = OidcIssuer.token_endpoint("operator")
    private_key = OpenSSL::PKey::RSA.generate(3072)
    jwk = JWT::JWK.new(private_key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = SecureRandom.urlsafe_base64(32)
    code = SecureRandom.urlsafe_base64(32)
    redirect_uri = client.redirect_uris.find { |uri| URI.parse(uri).path == "/oidc/callback" }
    transaction = create_finalized_transaction(redirect_uri:, verifier:, code:, thumbprint:)
    fields = {
      code:,
      redirect_uri:,
      client_id: client.client_id,
      code_verifier: verifier,
      client:,
      token_endpoint_uri: endpoint,
      request_method: "POST",
      expected_resource_type: "operator",
      request_id: SecureRandom.uuid,
    }

    wrong_realm = OidcAuthorizationCodeRedemptionService.call(
      **fields.merge(expected_resource_type: "client"), dpop_proof: nil,
    )

    assert_equal "unauthorized_client", wrong_realm.error
    nonce = OidcAuthorizationCodeRedemptionService.call(
      **fields, dpop_proof: make_proof(private_key, jwk, endpoint),
    )

    assert_equal "use_dpop_nonce", nonce.error
    assert_predicate nonce.dpop_nonce, :present?

    rejected = OidcAuthorizationCodeRedemptionService.call(
      **fields.merge(code_verifier: SecureRandom.urlsafe_base64(32)),
      dpop_proof: make_proof(private_key, jwk, endpoint, nonce: nonce.dpop_nonce),
    )

    assert_equal "invalid_grant", rejected.error
    assert_nil transaction.reload.authorization_grant_redeemed_at

    nonce = OidcAuthorizationCodeRedemptionService.call(
      **fields, dpop_proof: make_proof(private_key, jwk, endpoint),
    )

    assert_equal "use_dpop_nonce", nonce.error
    refresh = nil
    initial_jti = nil
    assert_difference -> { OpOrgGrant.count }, 1 do
      assert_no_difference -> { OpAppGrant.count } do
        result = OidcAuthorizationCodeRedemptionService.call(
          **fields, dpop_proof: make_proof(private_key, jwk, endpoint, nonce: nonce.dpop_nonce),
        )

        assert_predicate result, :success?, result.error_description
        assert_equal "DPoP", result.token_response.fetch(:token_type)
        refresh = result.token_response.fetch(:refresh_token)

        assert_predicate refresh, :present?
        assert_operator result.token_response.fetch(:refresh_token_expires_in), :>, 0
        id_claims, = JWT.decode(result.token_response.fetch(:id_token), nil, false)
        access_claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)
        initial_jti = access_claims.fetch("jti")

        assert_equal OidcIssuer.for_resource_type("operator"), id_claims.fetch("iss")
        assert_equal id_claims.fetch("iss"), access_claims.fetch("iss")
        assert_equal transaction.actor_ref, id_claims.fetch("sub")
        assert_equal thumbprint, access_claims.fetch("cnf").fetch("jkt")
      end
    end

    grant = OpOrgGrant.find_by!(oidc_client_id: client.client_id, subject_public_id: transaction.actor_ref)

    assert_equal thumbprint, grant.dpop_jkt
    assert_predicate transaction.reload.authorization_grant_redeemed_at, :present?

    refresh_fields = {
      grant_type: "refresh_token",
      client_id: client.client_id,
      refresh_token: refresh,
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
      token_endpoint_uri: endpoint,
      request_method: "POST",
      expected_resource_type: "operator",
    }
    result = OidcTokenExchangeCoordinator.new(
      **refresh_fields,
      client_assertion: OidcClientAssertionJwt.issue(client_id: client.client_id, token_url: endpoint),
      dpop_proof: make_proof(private_key, jwk, endpoint),
    ).call

    assert_predicate result, :success?, result.error_description
    assert_equal refresh, result.token_response.fetch(:refresh_token)
    root = OperatorToken.find_by!(public_id: transaction.browser_session_ref)

    refreshed_claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)
    step_up_jti = assert_step_up_exchange(client:, root:, grant:, fields:, private_key:, jwk:, endpoint:, thumbprint:)
    assert_equal 3, [initial_jti, refreshed_claims.fetch("jti"), step_up_jti].uniq.size
    refreshed = OidcTokenExchangeCoordinator.new(
      **refresh_fields,
      client_assertion: OidcClientAssertionJwt.issue(client_id: client.client_id, token_url: endpoint),
      dpop_proof: make_proof(private_key, jwk, endpoint),
    ).call

    assert_predicate refreshed, :success?, refreshed.error_description
    assert_equal refresh, refreshed.token_response.fetch(:refresh_token)
    assert_step_up_cancellation(client:, root:, grant:, verifier:, thumbprint:)
    assert_step_up_cancellation(client:, root:, grant:, verifier:, thumbprint:, policy_refused: true)
    assert_step_up_cancellation(client:, root:, grant:, verifier:, thumbprint:, expired: true)
    assert_step_up_exchange(client:, root:, grant:, fields:, private_key:, jwk:, endpoint:, thumbprint:) do
      OpAuthorityStopCommitter.stop_root(
        root:, cause: "revoke_others", principal_public_id: transaction.actor_ref,
        authority_evidence_ref: "org-refresh-stop",
      )
    end
    stopped = OidcTokenExchangeCoordinator.new(
      **refresh_fields,
      client_assertion: OidcClientAssertionJwt.issue(client_id: client.client_id, token_url: endpoint),
      dpop_proof: make_proof(private_key, jwk, endpoint),
    ).call

    assert_equal "invalid_grant", stopped.error
  end

  test "an Org code without a PAR DPoP key binds the token to the proof used at redemption" do
    client = OidcClientRegistry.find!("base-org-ww")
    endpoint = OidcIssuer.token_endpoint("operator")
    key = OpenSSL::PKey::RSA.generate(3_072)
    jwk = JWT::JWK.new(key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = SecureRandom.urlsafe_base64(32)
    code = SecureRandom.urlsafe_base64(32)
    redirect_uri = client.redirect_uris.find { |uri| URI.parse(uri).path == "/oidc/callback" }
    transaction = create_finalized_transaction(
      redirect_uri:, verifier:, code:, thumbprint: "P" * 43, state: "", nonce: "",
    )
    OperatorOidcParContext.find_by!(transaction_id: transaction.id).update!(dpop_jkt: "")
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

    nonce = OidcAuthorizationCodeRedemptionService.call(
      **fields, dpop_proof: make_proof(key, jwk, endpoint),
    )

    assert_equal "use_dpop_nonce", nonce.error

    result = OidcAuthorizationCodeRedemptionService.call(
      **fields, dpop_proof: make_proof(key, jwk, endpoint, nonce: nonce.dpop_nonce),
    )

    assert_predicate result, :success?, result.error_description
    access_claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)
    id_claims = SecurityJwtOidcIdTokenCodec.decode(
      id_token: result.token_response.fetch(:id_token), client_id: client.client_id,
      resource_type: "operator", jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type("operator"),
      issuer: OidcIssuer.for_resource_type("operator"),
    )
    grant = OpOrgGrant.find_by!(oidc_client_id: client.client_id, subject_public_id: transaction.actor_ref)

    assert_equal "", transaction.state
    assert_equal "", transaction.nonce
    assert_not id_claims.key?("nonce")
    assert_equal thumbprint, access_claims.dig("cnf", "jkt")
    assert_equal thumbprint, grant.dpop_jkt
    assert_equal "", grant.oidc_nonce
  end

  test "an authenticated Org code replay after expiry stops only the originating grant" do
    client = OidcClientRegistry.find!("base-org-ww")
    endpoint = OidcIssuer.token_endpoint("operator")
    key = OpenSSL::PKey::RSA.generate(3072)
    jwk = JWT::JWK.new(key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)
    verifier = SecureRandom.urlsafe_base64(32)
    code = SecureRandom.urlsafe_base64(32)
    redirect_uri = client.redirect_uris.find { |uri| URI.parse(uri).path == "/oidc/callback" }
    transaction = create_finalized_transaction(redirect_uri:, verifier:, code:, thumbprint:)
    fields = { code:,
               redirect_uri:,
               client:,
               client_id: client.client_id,
               code_verifier: verifier,
               token_endpoint_uri: endpoint,
               request_method: "POST",
               expected_resource_type: "operator", }
    exchange =
      lambda do |overrides = {}|
        nonce = DpopNonceService.generate(resource_type: "operator", jkt: thumbprint, htm: "POST", htu: endpoint)
        OidcAuthorizationCodeRedemptionService.call(
          **fields.merge(overrides), dpop_proof: make_proof(key, jwk, endpoint, nonce:),
        )
      end

    issued = exchange.call

    assert_predicate issued, :success?, issued.error_description
    grant = OpOrgGrant.find(OperatorOidcGrantIssuance.find(transaction.id).grant_id)
    code_row = OperatorOidcAuthorizationCode.find_by!(transaction_id: transaction.id)
    now = transaction.class.database_now
    code_row.update!(issued_at: now - 30.seconds, expires_at: now - 1.second)

    assert_equal "unauthorized_client", exchange.call(client_id: "core-org-jp").error
    assert_equal "invalid_grant", exchange.call(code_verifier: SecureRandom.urlsafe_base64(32)).error
    assert_not grant.reload.revoked?

    cutoff = code_row.reload.expires_at + 15.minutes
    tick = Rational(1, 1_000_000)
    [cutoff, cutoff + tick].each do |decision_time|
      result = OperatorOidcAuthorizationTransaction.stub(:database_now, decision_time) { exchange.call }

      assert_equal "invalid_grant", result.error
      assert_not grant.reload.revoked?
    end

    result = OperatorOidcAuthorizationTransaction.stub(:database_now, cutoff - tick) { exchange.call }

    assert_equal "invalid_grant", result.error
    assert_predicate grant.reload, :revoked?
    root = OperatorToken.find_by!(public_id: transaction.browser_session_ref)

    assert_predicate root, :currently_usable?
    newer = OpOrgGrant.create!(
      operator_token_id: root.id, oidc_client_id: client.client_id, authentication_epoch: root.authentication_epoch,
      oidc_scope: "openid", dpop_jkt: thumbprint, refresh_token_expires_at: now + 1.hour,
    )

    assert_equal "invalid_grant", exchange.call.error
    assert_predicate newer.reload, :active?
  end

  private

  def assert_step_up_cancellation(client:, root:, grant:, verifier:, thumbprint:, policy_refused: false, expired: false)
    redirect_uri = client.redirect_uris.find { |uri| URI.parse(uri).path == "/verification/oidc/callback" }
    transaction = create_step_up_transaction(client:, redirect_uri:, verifier:, thumbprint:)
    ceremony = OperatorStepUpCeremonyTransaction.create_transaction!(
      actor_ref: root.subject_public_id, session_ref: root.public_id,
      required_scope: "oidc_authorization", allowed_methods: ["passkey"],
    )
    OperatorOidcStepUpBinding.create!(
      authorization_transaction: transaction, step_up_ceremony_transaction: ceremony, grant:,
    )

    ceremony.update_columns(expires_at: ceremony.class.database_now) if expired

    url = BaseStepUpCancellation.call(ceremony:, policy_refused:)
    result = URI.decode_www_form(URI.parse(url).query).to_h

    error = policy_refused ? "unmet_authentication_requirements" : "access_denied"

    assert_equal [error, transaction.state, OidcIssuer.for_resource_type("operator")],
                 result.values_at("error", "state", "iss")
    assert_equal(expired ? "expired" : "canceled", ceremony.reload.status)
    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    assert_raises(BaseStepUpCancellation::Refused) { BaseStepUpCancellation.call(ceremony:) }

    audit = OperatorStepUpAuditOutbox.where(context_ref: ceremony.transaction_id).sole
    reason = expired ? "expired" : (policy_refused ? "policy_refused" : "user_cancelled")

    assert_equal reason, audit.reason_code
    assert_equal root.subject_public_id, audit.subject_ref
    assert_equal client.client_id, audit.client_id
    assert_equal Digest::SHA256.hexdigest(grant.public_id), audit.session_id_digest
  end

  def assert_step_up_exchange(client:, root:, grant:, fields:, private_key:, jwk:, endpoint:, thumbprint:, &stop)
    redirect_uri = client.redirect_uris.find { |uri| URI.parse(uri).path == "/verification/oidc/callback" }
    transaction = create_step_up_transaction(
      client:, redirect_uri:, verifier: fields.fetch(:code_verifier),
      thumbprint:,
    )
    ceremony = OperatorStepUpCeremonyTransaction.create_transaction!(
      actor_ref: root.subject_public_id, session_ref: root.public_id,
      required_scope: "oidc_authorization", allowed_methods: ["passkey"],
    )
    ceremony.record_verification!(
      method: "passkey", aal: "aal1", phishing_resistant: true, user_verified: true,
      verified_at: OperatorToken.database_now, verified_credential_ref: "verified-passkey",
    )
    OperatorOidcStepUpBinding.create!(
      authorization_transaction: transaction, step_up_ceremony_transaction: ceremony,
      grant:,
    )
    code = issue_step_up_code(ceremony, root)
    previous_grant = grant.reload.attributes
    stop&.call
    step_up_fields = fields.merge(code:, redirect_uri:)
    nonce = OidcAuthorizationCodeRedemptionService.call(
      **step_up_fields, dpop_proof: make_proof(private_key, jwk, endpoint),
    )
    result = OidcAuthorizationCodeRedemptionService.call(
      **step_up_fields, dpop_proof: make_proof(private_key, jwk, endpoint, nonce: nonce.dpop_nonce),
    )

    if stop
      assert_equal "invalid_grant", result.error
      assert_nil result.token_response
      return
    end

    assert_step_up_claims(result, ceremony:, grant:)
    assert_equal previous_grant, grant.reload.attributes

    assert_step_up_replay_refused(
      step_up_fields:, private_key:, jwk:, endpoint:, thumbprint:, grant:, root:, transaction:, previous_grant:,
    )
    access_claims, = JWT.decode(result.token_response.fetch(:access_token), nil, false)
    access_claims.fetch("jti")
  end

  def assert_step_up_claims(result, ceremony:, grant:)
    assert_predicate result, :success?, result.error_description
    assert_not result.token_response.key?(:refresh_token)
    claims, = JWT.decode(result.token_response.fetch(:id_token), nil, false)

    assert_equal grant.public_id, claims.fetch("sid")
    assert_equal OidcAuthorizeRequestResolver::STEP_UP_ACR, claims.fetch("acr")
    assert_equal ceremony.verified_at.to_i, claims.fetch("auth_time")
    assert_equal ["passkey"], claims.fetch("amr")
  end

  def assert_step_up_replay_refused(step_up_fields:, private_key:, jwk:, endpoint:, thumbprint:,
                                    grant:, root:, transaction:, previous_grant:)
    nonce = DpopNonceService.generate(resource_type: "operator", jkt: thumbprint, htm: "POST", htu: endpoint)
    replay = OidcAuthorizationCodeRedemptionService.call(
      **step_up_fields, dpop_proof: make_proof(private_key, jwk, endpoint, nonce:),
    )

    assert_equal "invalid_grant", replay.error
    assert_equal previous_grant, grant.reload.attributes
    assert_predicate root.reload, :currently_usable?
    assert_not OperatorOidcGrantIssuance.exists?(transaction.id)
    assert Chronicle.exists?(
      action: "authentication.security_event.authorization.failure", reason: "step_up_code_replay",
      request_id: step_up_fields.fetch(:request_id),
    )
  end

  def issue_step_up_code(ceremony, root)
    account = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil, claims: {
        "result" => "verified",
        "sub" => root.subject_public_id,
        "security_mode_id" => SecurityModeConfigurable::ADVANCED,
        "exp" => 1.minute.from_now.to_i,
      },
    )
    proof_client = Minitest::Mock.new.expect(
      :call, account, [], operation: "step_up_account_status",
                          attributes: { sub: root.subject_public_id },
    )
    callback = ClientAuthApiClient.stub(:new, ->(realm:) { proof_client }) { BaseStepUpCodeIssuer.call(ceremony:) }
    URI.decode_www_form(URI.parse(callback).query).to_h.fetch("code")
  end

  def create_step_up_transaction(client:, redirect_uri:, verifier:, thumbprint:)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "org", intent: "step_up",
      params: {
        client_id: client.client_id,
        redirect_uri:,
        response_type: "code",
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: challenge,
        code_challenge_method: "S256",
        prompt: "login",
      },
    ).transaction
    OperatorOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("operator"), realm: "org",
      dpop_jkt: thumbprint, prompt: "login", max_age: -1, browser_digest: SecureRandom.random_bytes(32),
    )
    transaction
  end

  def create_finalized_transaction(redirect_uri:, verifier:, code:, thumbprint:,
                                   state: SecureRandom.urlsafe_base64(32), nonce: SecureRandom.urlsafe_base64(32))
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "org", intent: "sign_in", params: {
        client_id: "base-org-ww",
        redirect_uri:,
        response_type: "code",
        scope: "openid",
        state:,
        nonce:,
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
