# frozen_string_literal: true

# Retained APP command evidence read by Visa::App::OidcAuthorizationResultFinalizer.
class OpAppGovernanceRevocationReceipt < OpBaseAppRecord
  self.implicit_order_column = "committed_at"
  UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/

  validates :command_id, :issuer, :command_digest, :command, :committed_at, presence: true
  validates :command_id, format: { with: UUID_PATTERN }
  validates :issuer, length: { maximum: 255 }
  validates :command_digest, length: { is: 32 }

  public

  def readonly? = persisted?
end
