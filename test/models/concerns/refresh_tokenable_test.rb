# typed: false
# frozen_string_literal: true

require "test_helper"

class RefreshTokenableTest < ActiveSupport::TestCase
  self.fixture_table_names = %w(client_tokens client_device_sessions)

  test "create! seeds refresh metadata and device session" do
    token = ClientToken.create!(
      authentication_epoch: 0, subject_public_id: "refresh-principal",
      device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ), user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )

    assert_predicate token.refresh_token_family_id, :present?
    assert_equal 0, token.refresh_token_generation
    assert_predicate token.device_session_id, :present?
    assert_predicate token.device_session, :present?
    assert_equal token.id, token.device_session.current_refresh_token_id
  end

  test "rotation makes the replacement token current for the same device session" do
    token = ClientToken.create!(
      authentication_epoch: 0,
      subject_public_id: "refresh-principal", device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ),
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      refresh_token: "rotation-current-pointer-verifier",
    )
    session = token.device_session
    result = ClientToken.rotate_refresh!(
      presented_refresh_digest: ClientToken.digest_refresh_token("rotation-current-pointer-verifier"),
    )
    replacement = result.fetch(:token)

    assert_equal :rotated, result.fetch(:status)
    assert_not_equal token.id, replacement.id
    assert_equal session.id, replacement.device_session_id
    assert_equal replacement.id, session.reload.current_refresh_token_id
  end

  test "full reauthentication carries the bound credential and outstanding renewal to the replacement root" do
    root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
    root.update!(
      user_token_binding_method_id: ClientTokenBindingMethod::DBSC,
      user_token_dbsc_status_id: ClientTokenDbscStatus::ACTIVE,
      dbsc_session_id: SecureRandom.uuid,
      dbsc_public_key: JWT::JWK.new(OpenSSL::PKey::EC.generate("prime256v1")).export,
    )
    digest = SHA3::Digest::SHA3_384.digest(SecureRandom.urlsafe_base64(32))
    expires_at = 1.minute.from_now.change(usec: 0)
    root.create_dbsc_credential!(secret_digest: digest, expires_at: expires_at)
    nonce = root.dbsc_challenges.create!(purpose: "renewal", challenge: SecureRandom.hex(16), expires_at: expires_at)
    original_session_id = root.dbsc_session_id

    result = ClientToken.replace_current_for_reauthentication!(
      token: root, authentication_event_at: Time.current, established_authentication_method: "passkey",
    )
    replacement = result.fetch(:token)

    assert_equal original_session_id, replacement.dbsc_session_id
    assert_equal digest, replacement.dbsc_credential.secret_digest
    assert_equal expires_at, replacement.dbsc_credential.expires_at
    assert_equal nonce.challenge, replacement.dbsc_challenges.find_by!(purpose: "renewal").challenge
    assert_nil root.reload.dbsc_credential
    assert_not root.dbsc_challenges.exists?
  end

  test "refresh_token= stores a digest and clears it when blank" do
    token = ClientToken.new(
      subject_public_id: "refresh-principal",
      device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ), user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )

    token.refresh_token = "verifier-1"

    assert_predicate token.refresh_token_digest, :present?

    token.refresh_token = ""

    assert_nil token.refresh_token_digest
  end

  test "refresh token replay is terminal and revokes the whole family" do
    original = ClientToken.create!(
      authentication_epoch: 0,
      subject_public_id: "refresh-principal", device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ),
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      refresh_token: "first-verifier",
    )
    original_refresh_token = ClientToken.build_refresh_token(original.public_id, "first-verifier")

    first_rotation = AuthRefreshTokenIssuer.call(resource_type: "client", refresh_token: original_refresh_token)
    replacement = first_rotation.fetch(:token)

    assert_predicate first_rotation, :success?
    assert_equal original.refresh_token_family_id, replacement.refresh_token_family_id

    replay = AuthRefreshTokenIssuer.call(resource_type: "client", refresh_token: original_refresh_token)

    assert_not_predicate replay, :success?
    assert_equal :refresh_token_reuse_detected, replay.reason
    assert_predicate original.reload, :expired_refresh?
    assert_predicate replacement.reload, :expired_refresh?

    replacement_reuse = AuthRefreshTokenIssuer.call(
      resource_type: "client",
      refresh_token: first_rotation.fetch(:refresh_token),
    )

    assert_not_predicate replacement_reuse, :success?
    assert_equal :inactive_token, replacement_reuse.reason
  end

  test "rotation releases a unique dbsc session id on the previous token" do
    original = ClientToken.create!(
      authentication_epoch: 0,
      subject_public_id: "refresh-principal", device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ),
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      refresh_token: "first-verifier",
    )
    original.update!(dbsc_session_id: "session-1")
    original_refresh_token = ClientToken.build_refresh_token(original.public_id, "first-verifier")

    result = AuthRefreshTokenIssuer.call(resource_type: "client", refresh_token: original_refresh_token)

    assert_predicate result, :success?
    assert_nil original.reload.dbsc_session_id
  end

  test "rotation preserves the authentication event time" do
    event_at = Time.utc(2026, 1, 2, 3, 4, 5)
    token = ClientToken.create!(
      authentication_epoch: 0, subject_public_id: "refresh-principal",
      device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ), authentication_event_at: event_at,
    )

    replacement = token.rotate_refresh_token!

    assert_equal event_at, token.reload.authentication_event_at
    assert_equal event_at, ClientToken.find_by!(public_id: replacement.split(".", 2).first).authentication_event_at
  end

  test "rotation uses the writer database clock for usage timestamps" do
    token = ClientToken.create!(
      authentication_epoch: 0, subject_public_id: "refresh-principal",
      device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ), user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )
    database_time = 1.hour.from_now

    ClientToken.stub(:database_now, database_time) do
      token.rotate_refresh_token!(now: nil)
    end

    assert_equal database_time.to_i, token.reload.last_used_at.to_i
    assert_equal database_time.to_i, token.device_session.reload.last_seen_at.to_i
  end

  test "class rotation accepts a writer-clock decision time" do
    ClientToken.create!(
      authentication_epoch: 0,
      subject_public_id: "refresh-principal", device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ),
      user_token_kind_id: ClientTokenKind::BROWSER_WEB,
      refresh_token: "class-rotation-verifier",
    )
    digest = ClientToken.digest_refresh_token("class-rotation-verifier")
    database_time = 1.hour.from_now

    result =
      ClientToken.stub(:database_now, database_time) do
        ClientToken.rotate_refresh!(presented_refresh_digest: digest, now: nil)
      end

    assert_equal :rotated, result.fetch(:status)
    assert_equal database_time.to_i, result.fetch(:previous_token).reload.last_used_at.to_i
  end

  test "expired_refresh? and active? reflect discarding time" do
    token = ClientToken.new(
      subject_public_id: "refresh-principal",
      device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ), user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )
    token.define_singleton_method(:discard_at) { 1.day.from_now }

    assert_not_predicate token, :expired_refresh?
    assert_predicate token, :active?

    token.define_singleton_method(:discard_at) { 1.minute.ago }

    assert_predicate token, :expired_refresh?
    assert_not_predicate token, :active?
  end

  test "missing or infinite expiry cannot make a refresh token active" do
    token = ClientToken.new(
      subject_public_id: "refresh-principal",
      device_session: ClientDeviceSession.create!(
        subject_public_id: "refresh-principal",
      ), user_token_kind_id: ClientTokenKind::BROWSER_WEB,
    )

    token.define_singleton_method(:discard_at) { -Float::INFINITY }

    assert_predicate token, :expired_refresh?
    assert_not_predicate token, :active?

    token.define_singleton_method(:discard_at) { Float::INFINITY }

    assert_predicate token, :expired_refresh?
    assert_not_predicate token, :active?

    token.define_singleton_method(:discard_at) { nil }

    assert_predicate token, :expired_refresh?
    assert_not_predicate token, :active?
  end
end
