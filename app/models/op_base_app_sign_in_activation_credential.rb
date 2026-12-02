# frozen_string_literal: true

class OpBaseAppSignInActivationCredential < OpBaseAppRecord
  self.table_name = "base_sign_in_activation_credentials"

  validates :activation_id, :encrypted_credentials, :expires_at, presence: true
  validates :grant_ref, presence: true, length: { is: 21 }
end
