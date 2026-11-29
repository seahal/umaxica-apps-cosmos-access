# typed: false
# frozen_string_literal: true

require "test_helper"

# The Visa root cookie is SameSite=Strict, so an authorization that arrives through a cross-site
# redirect is admitted with no visible root, while the same-origin resolution POST later presents the
# root that the browser held all along. Only a root of the authenticated actor may appear this way.
class BaseResultRootVisibilityTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  setup do
    @binding, ceremony, @transaction, = AuthAdmissionTestFactory.admit!
    @subject = PublicId.generate
    ceremony.record_authentication_evidence!(method: "passkey", subject_ref: @subject, authentication_epoch: 1)
    @transaction.register_authentication!(
      actor_ref: @subject, session_ref: ceremony.sid_digest, auth_method: "webauthn", acr: "aal2",
      authentication_event_at: ceremony.authentication_event_at,
    )
    @nonce = nonce_for(@binding)
  end

  test "a root admitted as absent still matches when the browser presents no root" do
    assert_equal @binding.id, validate!(base_token: nil).id
  end

  test "a root of the authenticated actor that was hidden at admission matches" do
    own_root = ClientToken.create!(subject_public_id: @subject, authentication_epoch: 0)

    assert_equal @binding.id, validate!(base_token: own_root).id
  end

  test "a root of another actor that was hidden at admission is refused" do
    other_root = ClientToken.create!(subject_public_id: PublicId.generate, authentication_epoch: 0)

    error = assert_raises(BaseAuthAdmissionCoordinator::Denied) { validate!(base_token: other_root) }

    assert_equal "return_binding_mismatch", error.code
  end

  test "an authorization result accepts a refreshed root from the admitted device session" do
    root = bind_existing_root!
    root.rotate_refresh_token!
    rotation = ClientToken.rotate_refresh!(presented_refresh_digest: root.refresh_token_digest)

    assert_equal :rotated, rotation.fetch(:status)
    refreshed_root = rotation.fetch(:token)

    assert_not_equal root.id, refreshed_root.id
    assert_equal root.device_session_id, refreshed_root.device_session_id
    assert_equal @binding.id, validate!(base_token: refreshed_root).id
  end

  test "an authorization result refuses a root from another device session of the same actor" do
    root = bind_existing_root!
    other_root = ClientToken.create!(subject_public_id: root.subject_public_id, authentication_epoch: 1)

    assert_not_equal root.device_session_id, other_root.device_session_id
    error = assert_raises(BaseAuthAdmissionCoordinator::Denied) { validate!(base_token: other_root) }

    assert_equal "return_binding_mismatch", error.code
  end

  test "an authorization result reports a missing admitted root after matching the browser marker" do
    bind_existing_root!

    error = assert_raises(BaseAuthAdmissionCoordinator::Denied) { validate!(base_token: nil) }

    assert_equal "return_binding_mismatch", error.code
    assert_equal "root_session_missing", error.context.fetch("reason")
  end

  test "a hidden root is refused before the authorization has an authenticated actor" do
    binding, _ceremony, transaction, = AuthAdmissionTestFactory.admit!
    root = ClientToken.create!(subject_public_id: PublicId.generate, authentication_epoch: 0)

    error =
      assert_raises(BaseAuthAdmissionCoordinator::Denied) do
        BaseAuthAdmissionCoordinator.validate_result_browser_binding!(
          transaction: transaction.reload, surface: "app", base_browser_nonce: nonce_for(binding), base_token: root,
        )
      end

    assert_equal "return_binding_mismatch", error.code
  end

  test "a hidden root of the authenticated actor in another browser is refused" do
    own_root = ClientToken.create!(subject_public_id: @subject, authentication_epoch: 0)

    error =
      assert_raises(BaseAuthAdmissionCoordinator::Denied) do
        validate!(base_token: own_root, nonce: SecureRandom.urlsafe_base64(32))
      end

    assert_equal "return_binding_mismatch", error.code
  end

  private

  def bind_existing_root!
    root = ClientToken.create!(subject_public_id: @subject, authentication_epoch: 1)
    @binding.update_columns(base_token_id: root.id)
    root
  end

  # AuthAdmissionTestFactory binds the browser digest to a nonce it does not return; rebinding the
  # digest to a nonce known here keeps the binding redeemed and changes only the browser fact.
  def nonce_for(binding)
    nonce = SecureRandom.urlsafe_base64(32)
    binding.update_columns(
      base_browser_digest: AuthAdmissionBinding.browser_digest(surface: "app", entry_ref: binding.entry_ref, nonce:),
    )
    nonce
  end

  def validate!(base_token:, nonce: @nonce)
    BaseAuthAdmissionCoordinator.validate_result_browser_binding!(
      transaction: @transaction.reload, surface: "app", base_browser_nonce: nonce, base_token:,
    )
  end
end
