# typed: false
# frozen_string_literal: true

module OidcLogoutOperation
  module_function

  def evidence_ref(realm:, client_id:, sid:, state:)
    digest = Digest::SHA256.hexdigest(JSON.generate([realm, client_id, sid, state]))
    "oidc_logout:#{digest}"
  end
end
