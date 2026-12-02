# frozen_string_literal: true

require "test_helper"
require "timeout"

class OidcCodeRedemptionConcurrencyTest < ActiveSupport::TestCase
  include AuthorityStopCleanup

  self.use_transactional_tests = false
  self.fixture_table_names = []

  # Fixtures are off and nothing rolls this class back, so a prior test's leftover reference rows
  # must not be what makes it pass: install every fixed reference id through the production API.
  setup do
    Rails.application.eager_load!
    ActiveRecord::Base.descendants.each do |model|
      next if model.abstract_class? || !model.respond_to?(:ensure_defaults!)

      model.ensure_defaults!
    end
    [OpAppAuthorityStopCause, OpOrgAuthorityStopCause].each do |model|
      model.insert_missing_fixed_ids!(OpAuthorityStopReference::CAUSES.values)
    end
    [OpAppAuthorityStopParticipantStatus, OpOrgAuthorityStopParticipantStatus].each do |model|
      model.insert_missing_fixed_ids!(OpAuthorityStopReference::PARTICIPANT_STATUSES.values)
    end
    [OpAppAuthorityStopScope, OpOrgAuthorityStopScope].each do |model|
      model.insert_missing_fixed_ids!(OpAuthorityStopReference::SCOPES.values)
    end
  end

  [
    ["app", "client", "base-app-ww", "core-app-jp", ClientToken, ClientDeviceSession,
     ClientOidcAuthorizationTransaction, ClientOidcParContext, ClientOidcAuthorizationCode,
     ClientOidcGrantIssuance, OpAppGrant, :client_token_id,],
    ["org", "operator", "base-org-ww", "core-org-jp", OperatorToken, OperatorDeviceSession,
     OperatorOidcAuthorizationTransaction, OperatorOidcParContext, OperatorOidcAuthorizationCode,
     OperatorOidcGrantIssuance, OpOrgGrant, :operator_token_id,],
  ].each do |realm, type, client_id, sibling_client, root_model, device_model, transaction_model,
             context_model, code_model, issuance_model, grant_model, root_key|
    test "#{realm} serializes the same code on separate database connections and stops only its grant" do
      now = root_model.database_now
      root = root_model.create!(
        subject_public_id: PublicId.generate, authentication_epoch: 0, authentication_event_at: now,
        established_authentication_method: "passkey", root_login_established_at: now,
      )
      sibling = grant_model.create!(
        root_key => root.id, :oidc_client_id => sibling_client, :authentication_epoch => 0,
        :refresh_token_expires_at => now + 30.minutes,
      )
      key = OpenSSL::PKey::RSA.generate(3072)
      jwk = JWT::JWK.new(key.public_key).export.stringify_keys
      jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      client = OidcClientRegistry.find!(client_id)
      redirect_uri = client.redirect_uris.find { |uri| URI(uri).path == "/oidc/callback" }
      verifier = SecureRandom.urlsafe_base64(32)
      transaction = OidcAuthorizationTransactionCoordinator.issue!(
        surface: realm, intent: "sign_in", params: {
          client_id:,
          redirect_uri:,
          response_type: "code",
          scope: "openid",
          state: SecureRandom.urlsafe_base64(32),
          nonce: SecureRandom.urlsafe_base64(32),
          code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
          code_challenge_method: "S256",
        },
      ).transaction
      context_model.create!(
        transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type(type), realm:,
        dpop_jkt: jkt, prompt: "omitted", max_age: -1, browser_digest: SecureRandom.random_bytes(32),
      )
      transaction.register_authentication!(
        actor_ref: root.subject_public_id, session_ref: SecureRandom.hex(32), auth_method: "webauthn",
        acr: "aal2", authentication_event_at: root.authentication_event_at,
      )
      code = nil
      transaction.finalize_base! do |locked, time|
        code, = code_model.issue!(transaction: locked, root:, now: time)
        { status: :success, browser_session_ref: root.public_id }
      end

      endpoint = OidcIssuer.token_endpoint(type)
      exchange =
        lambda do
          nonce = DpopNonceService.generate(resource_type: type, jkt:, htm: "POST", htu: endpoint)
          proof = JWT.encode(
            { htm: "POST", htu: endpoint, iat: Time.current.to_i, jti: SecureRandom.uuid, nonce: },
            key, "PS256", { typ: "dpop+jwt", jwk: },
          )
          OidcAuthorizationCodeRedemptionService.call(
            code:, redirect_uri:, client_id:, code_verifier: verifier, client:, dpop_proof: proof,
            token_endpoint_uri: endpoint, request_method: "POST", expected_resource_type: type,
          )
        end

      pids = Queue.new
      workers = []
      transaction_model.with_connection do |observer|
        transaction_model.transaction do
          transaction_model.lock.find(transaction.id)
          workers =
            Array.new(2) do
              Thread.new do
                transaction_model.with_connection do |connection|
                  pids << Integer(connection.select_value("SELECT pg_backend_pid()"))
                  exchange.call
                end
              end
            end
          Timeout.timeout(10) do
            backends = [pids.pop, pids.pop]

            assert_equal 2, backends.uniq.size
            loop do
              flunk("An exchange returned before lock release") unless workers.all?(&:alive?)
              blocked =
                backends.all? do |pid|
                  observer.exec_query("SELECT cardinality(pg_blocking_pids(#{pid}))").rows.dig(0, 0).positive?
                end
              break if blocked

              sleep 0.01
            end
          end
        end
      end
      results = Timeout.timeout(20) { workers.map(&:value) }

      winning, refused = results.partition(&:success?)

      assert_equal 1, winning.size
      assert_equal ["invalid_grant"], refused.map(&:error)
      assert_nil refused.sole.token_response
      response = winning.sole.token_response

      assert_predicate response.fetch(:refresh_token), :present?
      assert_predicate response.fetch(:id_token), :present?
      payload, = JWT.decode(response.fetch(:access_token), nil, false)
      origin = grant_model.where(device_session_id: root.device_session_id, oidc_client_id: client_id).sole
      issuance = issuance_model.where(authorization_transaction_id: transaction.id).sole

      assert_equal origin.public_id, payload.fetch("sid")
      assert_equal origin.id, issuance.grant_id
      assert_predicate origin, :revoked?
      assert_predicate sibling.reload, :active?
      assert_predicate root.reload, :currently_usable?
      stop = OpAuthorityStopCommitter::REALMS.fetch(realm)

      assert_equal [origin.id], stop.fetch(:grant_target).where(grant_id: [origin.id, sibling.id]).pluck(:grant_id)
      assert_not stop.fetch(:root_target).exists?(root_id: root.id)
    ensure
      workers&.each { |worker| worker.join(10) }
      if root
        grants = grant_model.where(device_session_id: root.device_session_id)
        delete_authority_stops_for!(realm:, root_ids: [root.id], grant_ids: grants.ids)
        transaction_model.where(id: transaction.id).delete_all if transaction
        grants.delete_all
        root_model.where(id: root.id).delete_all
        device_model.where(id: root.device_session_id).delete_all
      end
    end
  end
end
