# frozen_string_literal: true

# Reads the existing OP session and grant under the locks used by logout and redemption.
class BaseStepUpSessionBinding
  Binding = Data.define(:root, :grant)
  MODELS = {
    "client" => [ClientToken, ClientDeviceSession, OpAppGrant].freeze,
    "operator" => [OperatorToken, OperatorDeviceSession, OpOrgGrant].freeze,
  }.freeze

  class << self
    public

    def call(resource_type:, client_id:, current_root:)
      root_model, device_model, grant_model = MODELS.fetch(resource_type)
      return unless current_root.is_a?(root_model)

      device = device_model.lock.find_by(id: current_root.device_session_id)
      root = root_model.lock.find_by(id: current_root.id, device_session_id: device.id) if device
      now = root_model.database_now
      return unless usable?(root, device, now, resource_type:)

      grant = grant_model.lock.find_sole_by(device_session_id: device.id, oidc_client_id: client_id, revoked_at: nil)
      Binding.new(root:, grant:) if OpGrantRootBindingService.matches?(root:, device:, grant:)
    rescue ActiveRecord::RecordNotFound
      nil
    end

    private

    def usable?(root, device, now, resource_type:)
      root && device.usable? && device.current_refresh_token_id == root.id &&
        root.active_status?(now) && root.absolute_session_expiry > now &&
        root.subject_public_id == device.subject_public_id && root.strict_authentication_context_value.normal? &&
        (root.last_used_at || root.created_at) >= now - SecurityTokenLifetimes.idle_ttl_for(resource_type)
    rescue AuthenticationContextValue::UnknownContextError
      false
    end
  end
end
