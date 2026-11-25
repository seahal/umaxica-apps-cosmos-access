# frozen_string_literal: true

require "test_helper"

class BaseSessionRecoveryTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  REALMS = {
    app: [OpBaseAppRecord, ClientDeviceSession, ClientToken, OpAppGrant, :client_token_id],
    org: [OpBaseOrgRecord, OperatorDeviceSession, OperatorToken, OpOrgGrant, :operator_token_id],
  }.freeze

  REALMS.each_key do |affected_realm|
    test "administrative recovery in #{affected_realm} fences its current root and Base grant only" do
      sessions =
        REALMS.to_h do |realm, (record_model, device_model, root_model, grant_model, root_column)|
          principal = PublicId.generate
          device = device_model.create!(subject_public_id: principal)
          root = root_model.create!(authentication_epoch: 0, device_session: device, subject_public_id: principal)
          grant_fields = {
            root_column => root.id,
            :device_session_id => device.id,
            :authentication_epoch => 0,
            :oidc_client_id => "base-#{realm}-ww",
            :oidc_scope => "openid",
            :oidc_jti => SecureRandom.uuid,
            :refresh_token_expires_at => root_model.database_now + 10.minutes,
          }
          [realm, [record_model, device_model, root_model, root, grant_model.create!(grant_fields)]]
        end
      writer, devices, roots, old_root, old_grant = sessions.fetch(affected_realm)
      other_root, other_grant = sessions.except(affected_realm).values.first.last(2)

      assert_predicate old_grant, :active?
      assert_predicate other_grant, :active?

      writer.connected_to(role: :writing) do
        assert_predicate writer, :database_writer_available?

        current_roots = roots.where(id: devices.where(id: old_root.device_session_id).select(:current_refresh_token_id))
        current_roots.currently_usable_at(roots.database_now).find_each do |root|
          stop = OpAuthorityStopCommitter.stop_root(
            root:, cause: "administrative", principal_public_id: root.subject_public_id,
            authority_evidence_ref: "test:untrusted-writer-promotion",
          )

          assert_predicate stop, :stopped?
        end

        assert_not current_roots.currently_usable_at(roots.database_now).exists?
      end

      assert_predicate old_root.reload, :revoked?
      assert_not_predicate old_grant.reload, :active?
      assert_not_predicate other_root.reload, :revoked?
      assert_predicate other_grant.reload, :active?
    end
  end
end
