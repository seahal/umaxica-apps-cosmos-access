# typed: false
# frozen_string_literal: true

# PKCE S256 binding of a Code authorization transaction.
class ClientOidcAuthorizationPkceChallenge < OpBaseAppRecord
  belongs_to :oidc_authorization_transaction,
             class_name: "ClientOidcAuthorizationTransaction",
             inverse_of: :pkce_challenge

  validates :code_challenge, presence: true, length: { is: 43 },
                             format: { with: OidcAuthorizeRequestResolver::CODE_CHALLENGE_PATTERN }
  validates :code_challenge_method, inclusion: { in: ["S256"] }, length: { maximum: 8 }
  validates :oidc_authorization_transaction_id, uniqueness: true
end
