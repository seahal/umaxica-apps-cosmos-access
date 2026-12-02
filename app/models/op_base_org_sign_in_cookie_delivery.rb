# frozen_string_literal: true

class OpBaseOrgSignInCookieDelivery < OpBaseOrgRecord
  self.table_name = "base_sign_in_cookie_deliveries"

  validates :activation_id, :deadline_at, presence: true
  validates :locator_digest, presence: true, length: { is: 64 }
end
