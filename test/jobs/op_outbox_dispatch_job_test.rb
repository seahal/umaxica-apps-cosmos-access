# frozen_string_literal: true

require "test_helper"

# WU-15 sender (D-26, D-117, D-121, BX-4, BX-10): the authority-stop participant row is the outbox.
class OpOutboxDispatchJobTest < ActiveSupport::TestCase
  self.fixture_table_names = %w(client_tokens client_device_sessions)

  setup do
    root = client_tokens(:one)
    @device = client_device_sessions(:one)
    @grant = OpAppGrant.create!(
      authentication_epoch: 0,
      client_token_id: root.id, device_session_id: root.device_session_id,
      oidc_client_id: "core-app-jp", oidc_scope: "openid", oidc_jti: SecureRandom.uuid, last_used_at: Time.current,
      refresh_token_expires_at: 1.day.from_now,
    )
    OpAuthorityStopCommitter.stop_root(
      root:, cause: "browser_logout", principal_public_id: @device.subject_public_id, authority_evidence_ref: "a",
    )
    @event = OpAppAuthorityStopParticipant.find_by!(sid: @grant.public_id)
  end

  test "an acknowledged delivery makes the participant final" do
    sent = []
    OidcBackchannelLogoutClient.stub(
      :call, ->(endpoint:, logout_token:) {
               sent << [endpoint, logout_token]
               :acknowledged
             },
    ) do
      OpOutboxDispatchJob.perform_now
    end

    assert_equal [OidcClientStoresStaticClientStore.backchannel_logout_uri("core-app-jp")], sent.map(&:first)
    assert_equal status("acknowledged"), @event.reload.status_id
    assert_predicate @event, :final?
  end

  test "the delivered Logout Token is signed by the OP published key for exactly that client and sid" do
    token = nil
    OidcBackchannelLogoutClient.stub(
      :call, ->(endpoint:, logout_token:) {
               token = logout_token
               :acknowledged
             },
    ) do
      OpOutboxDispatchJob.perform_now
    end
    issuer_id = OidcIssuer.jwt_issuer_id_for_resource_type("client")
    published_jwks = JitSecurityJwtRegistry.jwks_for(issuer_id)
    header = JitSecurityJwtKeyring.parse_header(token)
    signing_jwk = published_jwks.fetch(:keys).find { |jwk| jwk.fetch("kid") == header.fetch("kid") }
    claims, verified_header = JWT.decode(
      token, JitSecurityJwtJwk.import_public_key(signing_jwk), true, { algorithms: ["PS256"] },
    )

    assert_equal "logout+jwt", verified_header.fetch("typ")
    assert_equal OidcIssuer.for_resource_type("client"), claims.fetch("iss")
    assert_equal ["core-app-jp"], claims.fetch("aud")
    assert_equal @grant.public_id, claims.fetch("sid")
    assert_equal({ OpLogoutTokenIssuer::EVENT => {} }, claims.fetch("events"))
    assert_not claims.key?("nonce")
    id_token = OidcIdTokenIssuer.call(
      resource_type: "client", subject: @device.subject_public_id,
      client: OidcClientRegistry.find!("core-app-jp"), nonce: "nonce", sid: @grant.public_id,
      acr: "aal1", amr: ["pwd"], auth_time: Time.current,
    )
    id_claims, id_header = decode_op_id_token_for_test(id_token, resource_type: "client")

    assert_equal "id-token+jwt", id_header.fetch("typ")
    assert_equal "nonce", id_claims.fetch("nonce")
    assert_equal @device.subject_public_id, id_claims.fetch("sub")

    assert_equal @grant.public_id, id_claims.fetch("sid")
    assert_equal id_claims.fetch("sid"), claims.fetch("sid")
    assert_equal @event.sid, claims.fetch("sid")
  end

  test "BX-4: redirect range, 400 and endpoint misconfiguration are refused; transient answers retry" do
    { "http_299" => "pending",
      "http_300" => "refused",
      "http_301" => "refused",
      "http_302" => "refused",
      "http_303" => "refused",
      "http_304" => "refused",
      "http_305" => "refused",
      "http_306" => "refused",
      "http_307" => "refused",
      "http_308" => "refused",
      "http_399" => "refused",
      "http_400" => "refused",
      "http_404" => "refused",
      "http_405" => "refused",
      "http_410" => "refused",
      "http_413" => "refused",
      "invalid_endpoint" => "refused",
      "http_401" => "pending",
      "http_403" => "pending",
      "http_429" => "pending",
      "http_500" => "pending",
      "http_503" => "pending",
      "transport_failure" => "pending", }.each do |outcome, expected|
      @event.update!(
        status_id: status("pending"), next_attempt_at: 1.second.ago, lease_expires_at: 1.second.ago,
        last_outcome: "none",
      )
      OidcBackchannelLogoutClient.stub(:call, outcome) { OpOutboxDispatchJob.perform_now }

      assert_equal [status(expected), outcome], [@event.reload.status_id, @event.last_outcome], outcome
    end
  end

  test "BX-4 alert outcomes log an error event for each misconfiguration class" do
    %w(http_401 http_403 http_404 http_405 http_410 http_413).each do |outcome|
      @event.update!(
        status_id: status("pending"), next_attempt_at: 1.second.ago, lease_expires_at: 1.second.ago,
        last_outcome: "none",
      )
      errors = []
      Rails.logger.stub(:error, ->(message) { errors << message }) do
        OidcBackchannelLogoutClient.stub(:call, outcome) { OpOutboxDispatchJob.perform_now }
      end

      assert_equal 1, errors.length, outcome
      assert_includes errors.sole, "oidc.backchannel_logout.delivery"
      assert_includes errors.sole, outcome
      assert_includes errors.sole, @event.client_id
      assert_equal outcome, @event.reload.last_outcome
    end
  end

  test "BX-10: a pending participant is expired at its deadline and never sent after it" do
    now = OpAppAuthorityStopParticipant.database_now + 1
    [-Rational(1, 1_000_000), 0, Rational(1, 1_000_000)].each do |offset|
      @event.update!(
        status_id: status("pending"), deadline_at: now + offset, next_attempt_at: now - 1, lease_expires_at: now - 1,
      )
      calls = 0
      OpAppAuthorityStopParticipant.stub(:database_now, now) do
        OidcBackchannelLogoutClient.stub(
          :call, ->(**) {
                   calls += 1
                   :acknowledged
                 },
        ) do
          OpOutboxDispatchJob.perform_now
        end
      end

      expected = offset.positive? ? "acknowledged" : "expired"

      assert_equal [expected, offset.positive? ? 1 : 0],
                   [OpAuthorityStopReference::PARTICIPANT_STATUSES.key(@event.reload.status_id), calls]
    end
  end

  test "a failed delivery is retried later and a second run does not resend inside the backoff" do
    calls = 0
    OidcBackchannelLogoutClient.stub(
      :call, ->(**) {
               calls += 1
               "http_503"
             },
    ) do
      OpOutboxDispatchJob.perform_now
      OpOutboxDispatchJob.perform_now
    end

    @event.reload

    assert_equal 1, calls
    assert_equal status("pending"), @event.status_id
    assert_equal ["http_503", 1], [@event.last_outcome, @event.delivery_attempts]
    assert_operator @event.next_attempt_at, :>, OpAppAuthorityStopParticipant.database_now
  end

  test "a transient RP delivery failure preserves the OP stop until a later delivery succeeds" do
    OidcBackchannelLogoutClient.stub(:call, "http_503") { OpOutboxDispatchJob.perform_now }

    assert_predicate ClientToken.find(@grant.client_token_id).reload, :revoked?
    assert_not_nil @grant.reload.revoked_at
    assert_equal [status("pending"), "http_503", 1],
                 [@event.reload.status_id, @event.last_outcome, @event.delivery_attempts]

    @event.update!(next_attempt_at: OpAppAuthorityStopParticipant.database_now - 1.second)
    OidcBackchannelLogoutClient.stub(:call, :acknowledged) { OpOutboxDispatchJob.perform_now }

    assert_predicate ClientToken.find(@grant.client_token_id).reload, :revoked?
    assert_not_nil @grant.reload.revoked_at
    assert_equal [status("acknowledged"), "acknowledged", 2],
                 [@event.reload.status_id, @event.last_outcome, @event.delivery_attempts]
  end

  test "a failed Base logout notification is final after one send" do
    @event.update!(client_id: "base-app-ww")
    OidcBackchannelLogoutClient.stub(:call, "http_503") { OpOutboxDispatchJob.perform_now }

    assert_equal [status("refused"), "http_503", 1],
                 [@event.reload.status_id, @event.last_outcome, @event.delivery_attempts]
    OidcBackchannelLogoutClient.stub(:call, ->(**) { flunk("Base must not be notified twice") }) do
      OpOutboxDispatchJob.perform_now
    end
  end

  test "a crashed Base logout delivery claim cannot be reclaimed" do
    @event.update_columns(client_id: "base-app-ww", lease_expires_at: 1.minute.ago, delivery_attempts: 1)
    OidcBackchannelLogoutClient.stub(:call, ->(**) { flunk("Base delivery must not be reclaimed") }) do
      OpOutboxDispatchJob.perform_now
    end

    assert_equal [status("refused"), "delivery_unknown", 1],
                 [@event.reload.status_id, @event.last_outcome, @event.delivery_attempts]
  end

  test "an expired lease from a crashed worker is picked up again" do
    @event.update_columns(lease_expires_at: 1.minute.ago, delivery_attempts: 1)
    OidcBackchannelLogoutClient.stub(:call, :acknowledged) { OpOutboxDispatchJob.perform_now }

    assert_equal status("acknowledged"), @event.reload.status_id
  end

  test "a live lease held by another worker is not dispatched twice" do
    @event.update_columns(lease_expires_at: 1.minute.from_now)
    OidcBackchannelLogoutClient.stub(:call, ->(**) { flunk("leased row must not be sent") }) do
      OpOutboxDispatchJob.perform_now
    end

    assert_equal status("pending"), @event.reload.status_id
  end

  test "a delayed failed worker cannot overwrite a successor delivery that already acknowledged" do
    now = OpAppAuthorityStopParticipant.database_now + 1
    deliveries = 0
    OpAppAuthorityStopParticipant.stub(:database_now, -> { now }) do
      OidcBackchannelLogoutClient.stub(
        :call, ->(**) {
                 deliveries += 1
                 if deliveries == 1
                   now += OpOutboxDispatchJob::LEASE + 1
                   OpOutboxDispatchJob.perform_now
                   "http_503"
                 else
                   :acknowledged
                 end
               },
      ) do
        OpOutboxDispatchJob.perform_now
      end
    end

    assert_equal 2, deliveries
    assert_equal 2, @event.reload.delivery_attempts
    assert_equal [status("acknowledged"), "acknowledged"], [@event.status_id, @event.last_outcome]
  end

  test "lease expiry one microsecond before at and after the writer clock controls redelivery" do
    now = OpAppAuthorityStopParticipant.database_now + 1
    [-Rational(1, 1_000_000), 0, Rational(1, 1_000_000)].each do |offset|
      @event.update!(lease_expires_at: now + offset, next_attempt_at: now - 1, status_id: status("pending"))
      calls = 0
      OpAppAuthorityStopParticipant.stub(:database_now, now) do
        OidcBackchannelLogoutClient.stub(
          :call, ->(**) {
                   calls += 1
                   :acknowledged
                 },
        ) do
          OpOutboxDispatchJob.perform_now
        end
      end

      assert_equal offset.positive? ? 0 : 1, calls, [offset, @event.reload.attributes, now].inspect
    end
  end

  test "backoff immediately below at and above saturation stays bounded even after prolonged outages" do
    now = OpAppAuthorityStopParticipant.database_now + 1
    [[11, 2048], [12, 3600], [13, 3600], [1_000_000, 3600]].each do |attempts, seconds|
      @event.update!(
        delivery_attempts: attempts - 1, lease_expires_at: now - 1, next_attempt_at: now - 1,
        status_id: status("pending"),
      )
      OpAppAuthorityStopParticipant.stub(:database_now, now) do
        OidcBackchannelLogoutClient.stub(:call, "http_503") do
          OpOutboxDispatchJob.perform_now
        end
      end

      assert_equal now + seconds, @event.reload.next_attempt_at
      assert_equal attempts, @event.delivery_attempts
    end
  end

  test "participant transition writers reject invalid lease and outcome values" do
    [nil, 0, -1, "30", 1.5].each do |lease_seconds|
      assert_raises(ArgumentError, lease_seconds.inspect) do
        @event.claim_delivery!(lease_seconds: lease_seconds)
      end
      assert_raises(ArgumentError, lease_seconds.inspect) do
        @event.renew_delivery_lease!(lease_seconds: lease_seconds)
      end
    end

    [nil, "", " ", [:acknowledged]].each do |outcome|
      assert_raises(ArgumentError, outcome.inspect) do
        @event.record_delivery_result!(outcome: outcome)
      end
    end

    [0, -1, 1.5, "30"].each do |retry_delay_seconds|
      assert_raises(ArgumentError, retry_delay_seconds.inspect) do
        @event.record_delivery_result!(outcome: "http_503", retry_delay_seconds: retry_delay_seconds)
      end
    end
    assert_raises(ArgumentError) do
      @event.record_delivery_result!(outcome: :acknowledged, retry_delay_seconds: 30)
    end

    assert_equal status("pending"), @event.reload.status_id
    assert_equal 0, @event.delivery_attempts
  end

  test "each pending transition expires the participant at the deadline" do
    now = OpAppAuthorityStopParticipant.database_now + 1
    pending_status = OpAuthorityStopReference.participant_status_id("pending")

    [
      [-> { @event.claim_delivery!(lease_seconds: 30) }, false],
      [-> { @event.renew_delivery_lease!(lease_seconds: 30) }, false],
      [-> { @event.record_delivery_result!(outcome: "http_503", retry_delay_seconds: 30) }, :expired],
    ].each do |transition, expected_result|
      @event.update!(
        status_id: pending_status, deadline_at: now, next_attempt_at: now - 1.second,
        lease_expires_at: now - 1.second, last_outcome: "before-deadline",
      )

      OpAppAuthorityStopParticipant.stub(:database_now, now) do
        assert_equal expected_result, transition.call
      end

      assert_equal status("expired"), @event.reload.status_id
      assert_equal "expired", @event.last_outcome
    end
  end

  test "non-pending participants ignore lease and expiry requests and return stale delivery results" do
    now = OpAppAuthorityStopParticipant.database_now

    OpAppAuthorityStopParticipant.stub(:database_now, now) do
      @event.record_delivery_result!(outcome: "http_404")

      assert_not @event.claim_delivery!(lease_seconds: 30)
      assert_not @event.renew_delivery_lease!(lease_seconds: 30)
      assert_equal :stale, @event.record_delivery_result!(outcome: "http_503", retry_delay_seconds: 30)
      assert_not @event.expire_delivery_if_due!
    end

    assert_equal [status("refused"), "http_404", now],
                 [@event.reload.status_id, @event.last_outcome, @event.lease_expires_at]
  end

  test "expiry writer leaves a live pending participant unchanged" do
    now = OpAppAuthorityStopParticipant.database_now + 1
    @event.update!(deadline_at: now + 1.second)

    OpAppAuthorityStopParticipant.stub(:database_now, now) do
      assert_not @event.expire_delivery_if_due!
    end

    assert_equal status("pending"), @event.reload.status_id
    assert_equal "none", @event.last_outcome
  end

  private

  def status(name) = OpAuthorityStopReference.participant_status_id(name)
end
