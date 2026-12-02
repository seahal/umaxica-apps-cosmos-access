# frozen_string_literal: true

class OpBaseAppSignInCookieDeliveryConsumption < OpBaseAppRecord
  self.table_name = "base_sign_in_cookie_delivery_consumptions"

  validates :delivery_id, :consumed_at, presence: true
end
