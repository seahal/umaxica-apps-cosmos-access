# frozen_string_literal: true

class OperatorConsumedPasskeyChallenge < OpBaseOrgRecord
  validates :challenge_digest, presence: true, length: { is: 64 }, format: { with: /\A[0-9a-f]{64}\z/ }
  validates :expires_at, presence: true

  def self.consume!(id:, expires_at:)
    transaction(requires_new: true) do
      create!(challenge_digest: Digest::SHA256.hexdigest(id), expires_at:)
    end
    true
  rescue ActiveRecord::RecordNotUnique
    false
  end

  public_class_method :consume!
end
