# typed: false
# frozen_string_literal: true

module BaseAppFapiAuthenticationProfile
  OIDC_METHODS = { "passkey" => "webauthn",
                   "google" => "google",
                   "apple" => "apple",
                   "email" => "otp",
                   "secret" => "secret", }.freeze
  ASSURANCE = { "webauthn" => "aal2",
                "google" => "aal1",
                "apple" => "aal1",
                "otp" => "aal1",
                "secret" => "aal1", }.freeze

  def self.matches?(oidc_method:, acr:, ceremony_method:)
    OIDC_METHODS[ceremony_method] == oidc_method && ASSURANCE.key?(oidc_method) && ASSURANCE.fetch(oidc_method) == acr
  end
  public_class_method :matches?
end
