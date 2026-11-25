# frozen_string_literal: true

class SettingsSocialLinkAdmissionOperation
  class Refused < StandardError; end

  class Unavailable < StandardError; end

  Admission = Data.define(:attempt_ref, :flow_id, :client_ref, :provider, :expires_at)

  def self.call(handoff:, api: ClientAuthApiClient.new)
    attempt_ref = handoff.fetch("attempt_ref")
    flow_id = handoff.fetch("flow_id")
    result = api.call(operation: "settings_social_link_admission", attributes: { attempt_ref: })
    raise Unavailable, "Social link admission unavailable" if result.unavailable?
    raise Refused, "Social link admission refused" unless result.verified?

    claims = result.claims
    unless claims["result"] == "admitted" && claims.fetch("flow").fetch("id") == flow_id
      raise Refused, "Social link admission does not identify this attempt"
    end

    Admission.new(
      attempt_ref:, flow_id:, client_ref: claims.fetch("sub"), provider: claims.fetch("provider"),
      expires_at: Time.iso8601(claims.fetch("expires_at")),
    )
  end
  public_class_method :call
end
