# typed: false
# frozen_string_literal: true

require "base64"

# Access signs the immutable credential facts Governance keeps with its passkey row. The record is
# a data-integrity envelope, not an authentication result; every assertion is still verified at
# Auth against the public key in this record.
module ClientAuthCredentialRecordJwt
  module_function

  TOKEN_TYPE = "base-auth-credential+jwt"
  VERSION = 1
  MAX_SIGN_COUNT = 4_294_967_295
  SUBJECT_FORMATS = { app: /\A[A-Za-z0-9_-]{21}\z/, org: /\A[0-9A-FGHJKMNPQRSTVWXYZ]{16}\z/ }.freeze
  BASE_SURFACES = { app: "BASE_APP", org: "BASE_ORG" }.freeze

  def issue(sub:, credential_id:, public_key:, user_handle:, backup_eligible:, sign_count:, realm: :app,
            now: Time.current)
    auth_surface = ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(realm)
    raise ArgumentError, "invalid passkey subject" unless sub.is_a?(String) && SUBJECT_FORMATS.fetch(realm).match?(sub)
    raise ArgumentError, "invalid passkey credential id" unless credential_id.is_a?(String) && credential_id.present?
    raise ArgumentError, "invalid passkey public key" unless public_key.is_a?(String) && public_key.present?
    raise ArgumentError, "invalid passkey user handle" unless user_handle.is_a?(String) && user_handle.present?
    raise ArgumentError, "invalid backup eligibility" unless [true, false].include?(backup_eligible)
    unless sign_count.is_a?(Integer) && sign_count.between?(0, MAX_SIGN_COUNT)
      raise ArgumentError, "invalid passkey sign count"
    end

    claims = {
      "iss" => JumpRtSurface.issuer_origin(auth_surface),
      "aud" => JumpRtSurface.return_origin(BASE_SURFACES.fetch(realm)),
      "iat" => now.to_i,
      "sub" => sub,
      "realm" => realm.to_s,
      "credential_id" => credential_id,
      "public_key" => Base64.urlsafe_encode64(public_key.b, padding: false),
      "user_handle" => user_handle,
      "backup_eligible" => backup_eligible,
      "sign_count" => sign_count,
      "version" => VERSION,
    }
    JitSecurityJwtKeyring.encode(
      claims, typ: TOKEN_TYPE, issuer_id: JitSecurityJwtRegistry.surface(auth_surface).id,
    )
  end
end
