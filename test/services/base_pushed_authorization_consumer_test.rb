# frozen_string_literal: true

require "test_helper"

class BasePushedAuthorizationConsumerTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  INVALID_RETRY_LOCATIONS = [
    "http://auth.example.test/ceremony_bindings",
    "https:///ceremony_bindings",
    "https://auth.example.test@other.example.test/ceremony_bindings",
  ].freeze

  test "the echoed browser consumes PAR once and can recover only its own redirect" do
    reference = SecureRandom.urlsafe_base64(32)
    client_id = "base-app-ww"
    now = ClientOidcPushedRequest.database_now
    pending = ClientOidcPushedRequest.create!(
      reference_digest: Digest::SHA256.digest(reference), issuer: OidcIssuer.for_resource_type("client"),
      realm: "app", client_id:, redirect_uri: OidcClientRegistry.find!(client_id).redirect_uris.first,
      scope: "openid", state: "state", nonce: "nonce", dpop_jkt: "j" * 43,
      code_challenge: "c" * 43, code_challenge_method: "S256", prompt: "omitted", max_age: -1,
      created_at: now, expires_at: now + 60.seconds,
    )
    request_uri = "#{OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX}#{reference}"
    issuance = BaseVisaCookieBootstrap.issue!(request_uri:, client_id:, realm: "app")
    browser_nonce = issuance.browser_nonce
    consumer = BasePushedAuthorizationConsumer.new(request_uri:, client_id:, browser_nonce:, realm: "app")
    location = "https://auth.example.test/ceremony_bindings"

    assert ClientOidcPushedRequest.exists?(pending.id)
    assert_raises(BaseVisaCookieBootstrap::Refused) do
      BaseVisaCookieBootstrap.complete!(
        ticket: issuance.ticket, browser_nonce: SecureRandom.urlsafe_base64(32),
        realm: "app",
      ) do
        flunk("the cookie must match")
      end
    end
    redirect = BaseVisaCookieBootstrap.complete!(ticket: issuance.ticket, browser_nonce:, realm: "app") { location }

    assert_equal location, redirect
    assert_not ClientOidcPushedRequest.exists?(pending.id)

    receipt = ClientOidcParReceipt.find(pending.id)

    INVALID_RETRY_LOCATIONS.each do |invalid_location|
      error = assert_raises(ActiveRecord::RecordInvalid) { receipt.update!(original_location: invalid_location) }

      assert error.record.errors.of_kind?(:original_location, :invalid)
      assert_equal location, receipt.reload.original_location
    end

    assert_equal "j" * 43, ClientOidcParContext.find(receipt.transaction_id).dpop_jkt
    assert_equal location, consumer.call { flunk("the original redirect must be reused") }
    foreign = BasePushedAuthorizationConsumer.new(
      request_uri:, client_id:, browser_nonce: SecureRandom.urlsafe_base64(32), realm: "app",
    )

    assert_raises(BasePushedAuthorizationConsumer::Refused) { foreign.call { flunk("no new redirect") } }
  end

  test "the Org browser consumes PAR once and can recover only its own redirect" do
    reference = SecureRandom.urlsafe_base64(32)
    client_id = "base-org-ww"
    now = OperatorOidcPushedRequest.database_now
    pending = OperatorOidcPushedRequest.create!(
      reference_digest: Digest::SHA256.digest(reference), issuer: OidcIssuer.for_resource_type("operator"),
      realm: "org", client_id:, redirect_uri: OidcClientRegistry.find!(client_id).redirect_uris.first,
      scope: "openid", state: "state", nonce: "nonce", dpop_jkt: "j" * 43,
      code_challenge: "c" * 43, code_challenge_method: "S256", prompt: "omitted", max_age: -1,
      created_at: now, expires_at: now + 60.seconds,
    )
    request_uri = "#{OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX}#{reference}"
    issuance = BaseVisaCookieBootstrap.issue!(request_uri:, client_id:, realm: "org")
    browser_nonce = issuance.browser_nonce
    assert_raises(ActiveRecord::RecordNotFound) do
      BaseVisaCookieBootstrap.complete!(ticket: issuance.ticket, browser_nonce:, realm: "app") {
        flunk("must stay in Org")
      }
    end

    consumer = BasePushedAuthorizationConsumer.new(request_uri:, client_id:, browser_nonce:, realm: "org")
    location = "https://auth.example.test/ceremony_bindings"

    assert OperatorOidcPushedRequest.exists?(pending.id)
    assert_raises(BaseVisaCookieBootstrap::Refused) do
      BaseVisaCookieBootstrap.complete!(
        ticket: issuance.ticket, browser_nonce: SecureRandom.urlsafe_base64(32),
        realm: "org",
      ) do
        flunk("the cookie must match")
      end
    end
    redirect = BaseVisaCookieBootstrap.complete!(ticket: issuance.ticket, browser_nonce:, realm: "org") { location }

    assert_equal location, redirect
    assert_not OperatorOidcPushedRequest.exists?(pending.id)

    receipt = OperatorOidcParReceipt.find(pending.id)

    INVALID_RETRY_LOCATIONS.each do |invalid_location|
      error = assert_raises(ActiveRecord::RecordInvalid) { receipt.update!(original_location: invalid_location) }

      assert error.record.errors.of_kind?(:original_location, :invalid)
      assert_equal location, receipt.reload.original_location
    end

    assert_equal "j" * 43, OperatorOidcParContext.find(receipt.transaction_id).dpop_jkt
    assert_equal location, consumer.call { flunk("the original redirect must be reused") }
    foreign = BasePushedAuthorizationConsumer.new(
      request_uri:, client_id:, browser_nonce: SecureRandom.urlsafe_base64(32), realm: "org",
    )

    assert_raises(BasePushedAuthorizationConsumer::Refused) { foreign.call { flunk("no new redirect") } }
  end

  test "App and Org consumption preserves empty sentinels in the transaction and PAR context" do
    [
      ["app", "client", "base-app-ww", ClientOidcPushedRequest, ClientOidcParReceipt,
       ClientOidcAuthorizationTransaction, ClientOidcParContext,],
      ["org", "operator", "base-org-ww", OperatorOidcPushedRequest, OperatorOidcParReceipt,
       OperatorOidcAuthorizationTransaction, OperatorOidcParContext,],
    ].each do |realm, resource_type, client_id, request_model, receipt_model, transaction_model, context_model|
      reference = SecureRandom.urlsafe_base64(32)
      now = request_model.database_now
      pending = request_model.create!(
        reference_digest: Digest::SHA256.digest(reference),
        issuer: OidcIssuer.for_resource_type(resource_type),
        realm:, client_id:, redirect_uri: OidcClientRegistry.find!(client_id).redirect_uris_by_realm.fetch(
          resource_type,
        ).first,
        scope: "openid", state: "", nonce: "", dpop_jkt: "",
        code_challenge: "c" * 43, code_challenge_method: "S256", prompt: "omitted", max_age: -1,
        created_at: now, expires_at: now + 60.seconds,
      )
      request_uri = "#{OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX}#{reference}"
      issuance = BaseVisaCookieBootstrap.issue!(request_uri:, client_id:, realm:)
      consumer = BasePushedAuthorizationConsumer.new(
        request_uri:, client_id:, browser_nonce: issuance.browser_nonce, realm:,
      )

      consumer.call { "https://auth.example.test/ceremony_bindings" }

      receipt = receipt_model.find_by!(reference_digest: pending.id)
      transaction = transaction_model.find(receipt.transaction_id)
      context = context_model.find(receipt.transaction_id)

      assert_equal "", transaction.state, "#{realm} state sentinel"
      assert_equal "", transaction.nonce, "#{realm} nonce sentinel"
      assert_equal "", context.dpop_jkt, "#{realm} DPoP sentinel"
      assert_not_nil transaction.state, "#{realm} persisted state is NOT NULL"
      assert_not_nil transaction.nonce, "#{realm} persisted nonce is NOT NULL"
    end
  end
end
