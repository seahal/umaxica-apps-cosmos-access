# frozen_string_literal: true

require "test_helper"

# WU-16 (two.md 5.8 v2, D-119, D-123, D-172, D-173): the one OP authority-stop primitive.
class OpAuthorityStopCommitterTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  self.fixture_table_names = []

  setup do
    @principal_public_id = PublicId.generate
    @device = ClientDeviceSession.create!(subject_public_id: @principal_public_id)
    @root = ClientToken.create!(
      authentication_epoch: 0, device_session: @device,
      subject_public_id: @device.subject_public_id,
    )
    @grants =
      %w(core-app-jp warp-app-jp).map do |client_id|
        OpAppGrant.create!(
          authentication_epoch: 0,
          client_token_id: @root.id, device_session_id: @root.device_session_id,
          oidc_client_id: client_id, oidc_scope: "openid", oidc_jti: SecureRandom.uuid, last_used_at: Time.current,
          refresh_token_expires_at: 1.day.from_now,
        )
      end
  end

  test "a root stop revokes the root and every grant and records targets and participants" do
    result = OpAuthorityStopCommitter.stop_root(
      root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
      authority_evidence_ref: "test",
    )
    stop = result.stop

    assert_not_predicate result, :replayed?
    assert_predicate @root.reload, :revoked?
    @grants.each { |grant| assert_not_nil grant.reload.revoked_at }
    assert_equal %w(browser_logout root), [stop.cause_name, OpAuthorityStopReference::SCOPES.key(stop.scope_id)]
    assert_equal [@principal_public_id, "app"], [stop.principal_public_id, stop.realm]
    assert_equal [@root.id], OpAppAuthorityStopRootTarget.where(stop_id: stop.id).map(&:root_id)
    assert_equal @grants.map(&:id).sort, OpAppAuthorityStopGrantTarget.where(stop_id: stop.id).map(&:grant_id).sort
    participants = OpAppAuthorityStopParticipant.where(stop_id: stop.id).order(:client_id)

    assert_equal %w(core-app-jp warp-app-jp), participants.map(&:client_id)
    assert_equal @grants.map(&:public_id).sort, participants.map(&:sid).sort
    participants.each do |participant|
      assert_equal OpAuthorityStopReference.participant_status_id("pending"), participant.status_id
      assert_equal OidcClientStoresStaticClientStore.backchannel_logout_uri(participant.client_id),
                   participant.endpoint_identity
      assert_operator participant.deadline_at, :>, participant.next_attempt_at
    end
    assert_not OpAppAuthorityStopEpochCutoff.exists?(stop_id: stop.id)
  end

  test "an app root stop does not query each grant's device session separately" do
    assert_no_device_session_n_plus_one(
      root: @root, principal_public_id: @principal_public_id, table_name: "client_device_sessions",
    )
  end

  test "an org root stop does not query each grant's device session separately" do
    operator_public_id = PublicId.generate
    operator_device = OperatorDeviceSession.create!(subject_public_id: operator_public_id)
    root = OperatorToken.create!(
      authentication_epoch: 0, device_session: operator_device, subject_public_id: operator_device.subject_public_id,
    )
    %w(core-org-jp warp-org-jp).each do |client_id|
      OpOrgGrant.create!(
        authentication_epoch: 0, operator_token_id: root.id, device_session_id: root.device_session_id,
        oidc_client_id: client_id, oidc_scope: "openid",
        oidc_jti: SecureRandom.uuid, last_used_at: Time.current, refresh_token_expires_at: 1.day.from_now,
      )
    end

    assert_no_device_session_n_plus_one(
      root:, principal_public_id: operator_public_id, table_name: "operator_device_sessions",
    )
  end

  test "the stop enqueues delivery after its commit" do
    assert_enqueued_with(job: OpOutboxDispatchJob) do
      OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test",
      )
    end
  end

  test "an App grant without a back-channel URI does not prevent the root and grants from stopping" do
    unknown_grant = OpAppGrant.create!(
      authentication_epoch: 0, client_token_id: @root.id,
      device_session_id: @root.device_session_id, oidc_client_id: "unknown-app-client",
      oidc_scope: "openid", oidc_jti: SecureRandom.uuid, last_used_at: Time.current,
      refresh_token_expires_at: 1.day.from_now,
    )

    result = OpAuthorityStopCommitter.stop_root(
      root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
      authority_evidence_ref: "test:unregistered-client",
    )

    assert_predicate result, :stopped?
    assert_predicate @root.reload, :revoked?
    (@grants + [unknown_grant]).each { |grant| assert_predicate grant.reload, :revoked? }
    assert_equal 1, OpAppAuthorityStop.count
    assert_equal 1, OpAppAuthorityStopRootTarget.where(stop_id: result.stop.id).count
    assert_equal 3, OpAppAuthorityStopGrantTarget.where(stop_id: result.stop.id).count
    participants = OpAppAuthorityStopParticipant.where(stop_id: result.stop.id)

    assert_equal %w(core-app-jp warp-app-jp), participants.order(:client_id).map(&:client_id)
    assert_not participants.exists?(client_id: "unknown-app-client")
  end

  test "an Org grant without a back-channel URI does not prevent the root and grants from stopping" do
    operator_public_id = PublicId.generate
    operator_device = OperatorDeviceSession.create!(subject_public_id: operator_public_id)
    root = OperatorToken.create!(
      authentication_epoch: 0, device_session: operator_device, subject_public_id: operator_device.subject_public_id,
    )
    grants =
      ["core-org-jp", "unknown-org-client"].map do |client_id|
        OpOrgGrant.create!(
          authentication_epoch: 0, operator_token_id: root.id, device_session_id: root.device_session_id,
          oidc_client_id: client_id, oidc_scope: "openid",
          oidc_jti: SecureRandom.uuid, last_used_at: Time.current, refresh_token_expires_at: 1.day.from_now,
        )
      end

    result = OpAuthorityStopCommitter.stop_root(
      root: root, cause: "browser_logout", principal_public_id: operator_public_id,
      authority_evidence_ref: "test:unregistered-client",
    )

    assert_predicate result, :stopped?
    assert_predicate root.reload, :revoked?
    grants.each { |grant| assert_predicate grant.reload, :revoked? }
    assert_equal 1, OpOrgAuthorityStop.count
    assert_equal 1, OpOrgAuthorityStopRootTarget.where(stop_id: result.stop.id).count
    assert_equal 2, OpOrgAuthorityStopGrantTarget.where(stop_id: result.stop.id).count
    participants = OpOrgAuthorityStopParticipant.where(stop_id: result.stop.id)

    assert_equal ["core-org-jp"], participants.map(&:client_id)
    assert_not participants.exists?(client_id: "unknown-org-client")
  end

  test "stop_grant revokes a client grant without a back-channel URI" do
    grant = OpAppGrant.create!(
      authentication_epoch: 0, client_token_id: @root.id, device_session_id: @root.device_session_id,
      oidc_client_id: "conformance-app-client", oidc_scope: "openid", oidc_jti: SecureRandom.uuid,
      last_used_at: Time.current, refresh_token_expires_at: 1.day.from_now,
    )

    result = OpAuthorityStopCommitter.stop_grant(
      grant:, cause: "token_revocation", principal_public_id: @principal_public_id,
      authority_evidence_ref: "test:grant-without-backchannel",
    )

    assert_predicate result, :stopped?
    assert_predicate grant.reload, :revoked?
    assert_predicate @root.reload, :currently_usable?
    assert OpAppAuthorityStopGrantTarget.exists?(stop_id: result.stop.id, grant_id: grant.id)
    assert_not OpAppAuthorityStopParticipant.exists?(stop_id: result.stop.id, grant_id: grant.id)
  end

  test "a re-run of the same stop returns the stored stop and writes nothing again" do
    first = OpAuthorityStopCommitter.stop_root(
      root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
      authority_evidence_ref: "test",
    )
    second = nil
    assert_no_difference ["OpAppAuthorityStop.count", "OpAppAuthorityStopParticipant.count"] do
      second = OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test",
      )
    end

    assert_predicate second, :replayed?
    assert_equal first.stop.id, second.stop.id
    assert_equal 1, OpAppAuthorityStop.where(id: first.stop.id).count
    assert_equal 2, OpAppAuthorityStopParticipant.where(stop_id: first.stop.id).count
  end

  test "an already revoked root is not stopped again" do
    OpAuthorityStopCommitter.stop_root(
      root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
      authority_evidence_ref: "test",
    )
    other = nil
    assert_no_difference "OpAppAuthorityStop.count" do
      other = OpAuthorityStopCommitter.stop_grant(
        grant: @grants.first, cause: "token_revocation", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test",
      )
    end

    assert_not_predicate other, :stopped?
  end

  test "a grant stop ends only that grant and keeps the root and sibling grants" do
    result = OpAuthorityStopCommitter.stop_grant(
      grant: @grants.first, cause: "refresh_reuse", principal_public_id: @principal_public_id,
      authority_evidence_ref: "test",
    )

    assert_equal "refresh_reuse", result.stop.cause_name
    assert_not_nil @grants.first.reload.revoked_at
    assert_nil @grants.last.reload.revoked_at
    assert_not_predicate @root.reload, :revoked?
    assert_equal [@grants.first.id], OpAppAuthorityStopGrantTarget.where(stop_id: result.stop.id).map(&:grant_id)
    assert_empty OpAppAuthorityStopRootTarget.where(stop_id: result.stop.id)
    assert_equal 1, OpAppAuthorityStopParticipant.where(stop_id: result.stop.id).count
  end

  test "a principal stop records its cutoff and every revoked root; zero roots is a recorded stop" do
    second_device = ClientDeviceSession.create!(subject_public_id: @principal_public_id)
    second_root = ClientToken.create!(
      authentication_epoch: 0, device_session: second_device, subject_public_id: second_device.subject_public_id,
    )
    result = OpAuthorityStopCommitter.stop_principal(
      realm: "app", roots: [@root, second_root], cause: "identity_stop", principal_public_id: @principal_public_id,
      authority_evidence_ref: "event-1", cutoff_epoch: 1,
    )

    assert_equal [@root.id, second_root.id].sort,
                 OpAppAuthorityStopRootTarget.where(stop_id: result.stop.id).map(&:root_id).sort
    assert_equal 1, OpAppAuthorityStopEpochCutoff.find_by!(stop_id: result.stop.id).cutoff_epoch
    empty = OpAuthorityStopCommitter.stop_principal(
      realm: "app", roots: [], cause: "administrative", principal_public_id: @principal_public_id,
      authority_evidence_ref: "event-2", cutoff_epoch: 2,
    )

    assert_predicate empty, :stopped?
    assert_empty OpAppAuthorityStopRootTarget.where(stop_id: empty.stop.id)
  end

  test "a stop without an established principal or evidence is refused before any write" do
    stops_before = OpAppAuthorityStop.count
    assert_raises(OpAuthorityStopCommitter::Refused) do
      OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "browser_logout", principal_public_id: "", authority_evidence_ref: "test",
      )
    end
    assert_raises(OpAuthorityStopCommitter::Refused) do
      OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "browser_logout", principal_public_id: @principal_public_id, authority_evidence_ref: "",
      )
    end
    assert_raises(OpAuthorityStopCommitter::Refused) do
      OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "browser_logout", principal_public_id: @principal_public_id,
        authority_evidence_ref: "x" * 129,
      )
    end
    assert_raises(KeyError) do
      OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "session_limit", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test",
      )
    end
    assert_not_predicate @root.reload, :revoked?
    assert_equal stops_before, OpAppAuthorityStop.count
  end

  test "cause and scope must match the accepted authority-stop matrix" do
    stops_before = OpAppAuthorityStop.count
    assert_raises(ArgumentError) do
      OpAuthorityStopCommitter.stop_root(
        root: @root, cause: "refresh_reuse", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test",
      )
    end
    assert_raises(ArgumentError) do
      OpAuthorityStopCommitter.stop_grant(
        grant: @grants.first, cause: "browser_logout", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test",
      )
    end
    assert_raises(ArgumentError) do
      OpAuthorityStopCommitter.stop_principal(
        realm: "app", roots: [], cause: "browser_logout", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test", cutoff_epoch: 1,
      )
    end
    assert_raises(ArgumentError) do
      OpAuthorityStopCommitter.stop_principal(
        realm: "app", roots: [], cause: "identity_stop", principal_public_id: @principal_public_id,
        authority_evidence_ref: "test", cutoff_epoch: 0,
      )
    end

    assert_not_predicate @root.reload, :revoked?
    assert_equal stops_before, OpAppAuthorityStop.count
  end

  private

  def assert_no_device_session_n_plus_one(root:, principal_public_id:, table_name:)
    n_plus_one_queries =
      Prosopite.pause do
        Prosopite.n_plus_one_queries do
          result = OpAuthorityStopCommitter.stop_root(
            root:, cause: "browser_logout", principal_public_id:,
            authority_evidence_ref: "test:n-plus-one",
          )

          assert_predicate result, :stopped?
        end
      end
    device_session_queries =
      n_plus_one_queries.flat_map { |notification| notification.fetch(:queries) }
        .grep(/\bFROM "#{Regexp.escape(table_name)}"/i)

    assert_empty device_session_queries, "stopping multiple grants must not repeat device-session lookups"
  end
end
