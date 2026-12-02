# frozen_string_literal: true

require "test_helper"
require "timeout"

class VisaDbscRenewalReplayTest < ActionDispatch::IntegrationTest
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

  {
    "app" => [ClientToken, ClientDeviceSession, "PUBLIC_VISA_SERVICE_URL"],
    "org" => [OperatorToken, OperatorDeviceSession, "PUBLIC_VISA_STAFF_URL"],
  }.each do |realm, (token_class, device_class, host_key)|
    test "Visa #{realm} consumes a renewal proof without iat only once across concurrent requests" do
      device = device_class.create!(subject_public_id: PublicId.generate)
      root = token_class.create!(
        authentication_epoch: 0, subject_public_id: device.subject_public_id, device_session: device,
      )
      key = OpenSSL::PKey::EC.generate("prime256v1")
      session_id = SecureRandom.uuid
      root.update!(
        DbscRecordAdapter.binding_method_attribute(root) => DbscRecordAdapter.binding_method_class(root)::DBSC,
        DbscRecordAdapter.dbsc_status_attribute(root) => DbscRecordAdapter.dbsc_status_class(root)::ACTIVE,
        :dbsc_session_id => session_id, :dbsc_public_key => JWT::JWK.new(key).export,
      )
      refresh = root.rotate_refresh_token!
      refresh_digest = root.refresh_token_digest
      nonce = root.dbsc_challenges.create!(
        purpose: "renewal", challenge: SecureRandom.hex(16), expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now,
      )
      host = ENV.fetch(host_key)
      path = "/dbsc/session"
      proof = JWT.encode(
        { "jti" => nonce.challenge, "aud" => "https://#{host}#{path}" },
        key, "ES256", { "typ" => "dbsc+jwt" },
      )
      headers = {
        "Sec-Secure-Session-Id" => DbscHeaderSerializer.string(session_id),
        "Secure-Session-Response" => DbscHeaderSerializer.string(proof),
      }
      browsers =
        Array.new(2) do
          open_session.tap do |browser|
            browser.host!(host)
            browser.https!
            browser.cookies[AuthenticationCookieName.refresh] = refresh
          end
        end

      ActiveRecord::Base.connection_handler.clear_active_connections!
      ready = Queue.new
      start = Queue.new
      workers =
        browsers.map do |browser|
          Thread.new do
            ready << true
            start.pop
            browser.post(path, headers: headers, as: :json)
            [browser.response.status, browser.response.cookies.key?(AuthenticationCookieName.dbsc)]
          end
        end
      results =
        Timeout.timeout(10) do
          workers.size.times { ready.pop }
          workers.size.times { start << true }
          workers.map(&:value)
        end

      assert_equal [[204, true], [422, false]], results.sort
      assert_not root.dbsc_challenges.exists?(purpose: "renewal")
      assert_equal refresh_digest, root.reload.refresh_token_digest
      assert_nil root.rotated_at
    ensure
      workers&.each { |worker| worker.join(10) }
      device&.update!(current_refresh_token_id: nil)
      root&.destroy!
      device&.reload&.destroy!
    end
  end
end
