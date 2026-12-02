# frozen_string_literal: true

class OpBaseOrgSignInPriorRevocation < OpBaseOrgRecord
  self.table_name = "base_sign_in_prior_revocations"

  validates :reservation_id, :prior_root_session_id, presence: true
end
