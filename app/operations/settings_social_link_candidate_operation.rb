# frozen_string_literal: true

class SettingsSocialLinkCandidateOperation
  class Refused < StandardError; end

  class Unavailable < StandardError; end

  def self.call(admission:, outcome:, principal: nil, api: ClientAuthApiClient.new)
    attributes = { attempt_ref: admission.attempt_ref,
                   sub: admission.client_ref,
                   provider: admission.provider,
                   outcome:, }
    expected_result =
      case outcome
      when "verified"
        unless principal.is_a?(ExternalAuthentication::VerifiedPrincipal) && principal.provider == admission.provider
          raise Refused, "Verified principal does not match the admitted provider"
        end

        attributes.merge!(
          provider_issuer: principal.issuer, provider_subject: principal.subject, provider_audience: principal.audience,
        )
        "candidate_received"
      when "cancelled", "refused"
        raise ArgumentError, "Terminal social link outcomes cannot carry a provider principal" if principal

        outcome
      else
        raise ArgumentError, "Unknown social link candidate outcome"
      end
    result = api.call(operation: "settings_social_link_candidate", attributes:)
    raise Unavailable, "Social link candidate submission unavailable" if result.unavailable?
    raise Refused, "Social link candidate submission refused" unless result.verified?

    claims = result.claims
    flow = claims.fetch("flow")
    unless claims.fetch("result") == expected_result && flow.fetch("id") == admission.flow_id
      raise Refused, "Social link candidate response does not match the submission"
    end

    query = { flow_id: flow.fetch("id"), flow_version: flow.fetch("version") }.to_query
    "#{JumpRtSurface.return_origin("BASE_APP")}/identity/social/completion?#{query}"
  end
  public_class_method :call
end
