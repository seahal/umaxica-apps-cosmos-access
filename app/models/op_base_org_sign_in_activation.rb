# frozen_string_literal: true

class OpBaseOrgSignInActivation < OpBaseOrgRecord
  self.table_name = "base_sign_in_activations"

  validates :reservation_id, :root_session_id, :activated_at, presence: true
  validates :completion_id, presence: true, length: { is: 21 }
end
