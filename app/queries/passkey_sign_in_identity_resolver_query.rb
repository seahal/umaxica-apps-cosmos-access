# typed: false
# frozen_string_literal: true

# Resolves an App sign-in identifier through Governance's authoritative contact bindings.
class PasskeySignInIdentityResolverQuery
  Identity = Data.define(:subject_ref)

  def initialize(api_client: ClientAuthApiClient.new)
    @api_client = api_client
  end

  public

  def call(identifier:, identifier_type:)
    return unless identifier.is_a?(String)

    normalized_identifier =
      case identifier_type
      when :email then IdentifierBlindIndex.normalize_email(identifier)
      when :telephone then IdentifierBlindIndex.normalize_telephone(identifier)
      end
    return unless normalized_identifier

    result = api_client.call(
      operation: "passkey_identity_lookup",
      attributes: { identifier: normalized_identifier },
    )
    return unless result.verified? && result.claims["result"] == "resolved"

    Identity.new(subject_ref: result.claims.fetch("sub"))
  end

  private

  attr_reader :api_client
end
