# frozen_string_literal: true

class ClientSettingsPasskeyCandidate < OpBaseAppRecord
  belongs_to :enrollment, class_name: "ClientSettingsPasskeyEnrollment", inverse_of: :candidate
  encrypts :payload

  validates :payload, presence: true

  public

  def data = JSON.parse(payload)
end
