# typed: false
# frozen_string_literal: true

module DeviceSessionable
  extend ActiveSupport::Concern
  include ::PublicId
  include ::RefreshTokenShared

  STATUS_ACTIVE = 1
  STATUS_REVOKED = 104

  public

  def revoked?
    revoked_at.present? || status_id == STATUS_REVOKED
  end

  def usable?
    !revoked? && status_id == STATUS_ACTIVE
  end

  def revoke!(reason: "user_logout", now: nil)
    with_lock do
      return self if status_id == STATUS_REVOKED

      decision_time = now || self.class.database_now
      update!(status_id: STATUS_REVOKED, revoked_at: revoked_at || decision_time, revoke_reason: reason)
      self
    end
  end
end
