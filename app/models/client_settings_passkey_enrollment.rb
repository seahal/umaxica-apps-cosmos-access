# frozen_string_literal: true

class ClientSettingsPasskeyEnrollment < OpBaseAppRecord
  encrypts :payload

  has_one :candidate, class_name: "ClientSettingsPasskeyCandidate", inverse_of: :enrollment, dependent: :destroy

  validates :browser_digest, presence: true, length: { maximum: 64 }, format: { with: /\A[0-9a-f]{64}\z/ }
  validates :payload, :expires_at, presence: true

  scope :live_at, ->(time) { where("expires_at > ?", time) }

  public

  def data = JSON.parse(payload)

  def discard_for_cancellation!
    with_lock do
      live = expires_at > self.class.database_now
      raise ActiveRecord::RecordNotFound, "passkey enrollment is no longer live" unless live

      # Load the dependent candidate after acquiring the enrollment lock.
      self.class.preload(:candidate).find(id).destroy!
    end
  end
end
