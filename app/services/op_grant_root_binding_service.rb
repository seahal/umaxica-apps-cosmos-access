# frozen_string_literal: true

# Resolves the historical issuance root when checking a live grant's OP session binding.
class OpGrantRootBindingService
  class << self
    public

    def matches?(root:, device:, grant:)
      return false unless grant.device_session_id == device.id && !grant.revoked? &&
        root.device_session_id == device.id

      case grant
      when OpAppGrant
        return false unless root.is_a?(ClientToken) && device.is_a?(ClientDeviceSession)

        issued_root_id = grant.client_token_id
      when OpOrgGrant
        return false unless root.is_a?(OperatorToken) && device.is_a?(OperatorDeviceSession)

        issued_root_id = grant.operator_token_id
      else
        return false
      end

      issued_root = root.class.find_by(id: issued_root_id, device_session_id: device.id)
      return false unless issued_root

      family = root.refresh_token_family_id
      issued_family = issued_root.refresh_token_family_id
      if family.blank? || issued_family.blank?
        Rails.logger.warn("op.grant_binding.missing_refresh_token_family")
        return false
      end

      family == issued_family &&
        issued_root.refresh_token_generation <= root.refresh_token_generation &&
        (issued_root.id == root.id || same_authentication_event?(issued_root, root))
    end

    private

    def same_authentication_event?(issued_root, root)
      # Full reauthentication currently keeps the family but records a new authentication event.
      root.authentication_event_at.present? && issued_root.authentication_event_at == root.authentication_event_at
    end
  end
end
