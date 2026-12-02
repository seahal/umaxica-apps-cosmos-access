# frozen_string_literal: true

class OpBaseOrgSignInReservation < OpBaseOrgRecord
  self.table_name = "base_sign_in_reservations"

  attr_readonly :public_id, :authorization_transaction_id, :client_id, :subject_ref,
                :browser_binding_digest, :sender_thumbprint, :authentication_evidence_id, :deadline_at

  validates :public_id, presence: true, length: { is: 21 }
  validates :subject_ref, presence: true, length: { maximum: 21 }
  validates :authorization_transaction_id, :client_id, :browser_binding_digest,
            :sender_thumbprint, :authentication_evidence_id, :deadline_at, presence: true
  validates :state, inclusion: { in: %w(pending activated cancelled expired) }
  validates :revision, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
