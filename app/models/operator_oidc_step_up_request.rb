# frozen_string_literal: true

class OperatorOidcStepUpRequest < OpBaseOrgRecord
  self.primary_key = :reference_digest

  validates :reference_digest, :claims_digest, presence: true, length: { is: 32 }
  validates :acr, :expires_at, presence: true
end
