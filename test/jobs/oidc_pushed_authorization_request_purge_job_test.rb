# typed: false
# frozen_string_literal: true

require "test_helper"

class OidcPushedAuthorizationRequestPurgeJobTest < ActiveJob::TestCase
  self.fixture_table_names = []

  setup do
    ClientOidcPushedRequest.delete_all
    ClientOidcParReceipt.delete_all
    ClientOidcParContext.delete_all
    OperatorOidcPushedRequest.delete_all
    OperatorOidcParReceipt.delete_all
    OperatorOidcParContext.delete_all
  end

  test "purges expired PAR payloads in both realms and keeps live payloads" do
    app_client = OidcClientRegistry.find!("base-app-ww")
    org_client = OidcClientRegistry.find!("base-org-ww")
    app_now = ClientOidcPushedRequest.database_now
    org_now = OperatorOidcPushedRequest.database_now
    expired_app = ClientOidcPushedRequest.create!(
      reference_digest: Digest::SHA256.digest("expired-app"),
      issuer: OidcIssuer.for_resource_type("client"),
      realm: "app",
      client_id: app_client.client_id,
      redirect_uri: app_client.redirect_uris_by_realm.fetch("client").first,
      scope: "openid",
      state: "expired-app-state",
      nonce: "expired-app-nonce",
      dpop_jkt: "A" * 43,
      code_challenge: "B" * 43,
      code_challenge_method: "S256",
      prompt: "omitted",
      max_age: -1,
      created_at: app_now - 61.seconds,
      expires_at: app_now - 1.second,
    )
    live_app = ClientOidcPushedRequest.create!(
      reference_digest: Digest::SHA256.digest("live-app"),
      issuer: OidcIssuer.for_resource_type("client"),
      realm: "app",
      client_id: app_client.client_id,
      redirect_uri: app_client.redirect_uris_by_realm.fetch("client").first,
      scope: "openid",
      state: "live-app-state",
      nonce: "live-app-nonce",
      dpop_jkt: "C" * 43,
      code_challenge: "D" * 43,
      code_challenge_method: "S256",
      prompt: "omitted",
      max_age: -1,
      created_at: app_now,
      expires_at: app_now + 60.seconds,
    )
    expired_org = OperatorOidcPushedRequest.create!(
      reference_digest: Digest::SHA256.digest("expired-org"),
      issuer: OidcIssuer.for_resource_type("operator"),
      realm: "org",
      client_id: org_client.client_id,
      redirect_uri: org_client.redirect_uris_by_realm.fetch("operator").first,
      scope: "openid",
      state: "expired-org-state",
      nonce: "expired-org-nonce",
      dpop_jkt: "E" * 43,
      code_challenge: "F" * 43,
      code_challenge_method: "S256",
      prompt: "omitted",
      max_age: -1,
      created_at: org_now - 61.seconds,
      expires_at: org_now - 1.second,
    )

    OidcPushedAuthorizationRequestPurgeJob.perform_now(batch_size: 1)

    assert_not ClientOidcPushedRequest.exists?(expired_app.reference_digest)
    assert ClientOidcPushedRequest.exists?(live_app.reference_digest)
    assert_not OperatorOidcPushedRequest.exists?(expired_org.reference_digest)
  end

  test "purges expired retry receipts but leaves transaction context for retention cleanup" do
    client = OidcClientRegistry.find!("base-app-ww")
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app",
      intent: "authentication",
      params: {
        response_type: "code",
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
        code_challenge: "G" * 43,
        code_challenge_method: "S256",
        nonce: "receipt-parent-nonce",
        scope: "openid",
        state: "receipt-parent-state",
      },
    ).transaction
    ClientOidcParContext.create!(
      transaction_id: transaction.id,
      issuer: OidcIssuer.for_resource_type("client"),
      realm: "app",
      dpop_jkt: "H" * 43,
      prompt: "omitted",
      max_age: -1,
      browser_digest: SecureRandom.random_bytes(32),
    )
    receipt = ClientOidcParReceipt.create!(
      reference_digest: Digest::SHA256.digest("expired-receipt"),
      transaction_id: transaction.id,
      original_location: "https://base.example/oidc/callback?code=short-lived",
      expires_at: ClientOidcParReceipt.database_now - 1.second,
    )

    OidcPushedAuthorizationRequestPurgeJob.perform_now(batch_size: 1)

    assert_not ClientOidcParReceipt.exists?(receipt.reference_digest)
    assert ClientOidcParContext.exists?(transaction.id)
  end
end
