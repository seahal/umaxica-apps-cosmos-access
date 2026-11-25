# typed: false
# frozen_string_literal: true

require "jwt"

module BaseAppH3CredentialRecord
  def self.issue(subject:, credential_id:, public_key:, user_handle:, backup_eligible:, sign_count:, now: Time.current)
    claims = {
      iss: JumpRtSurface.issuer_origin("AUTH_APP"),
      aud: JumpRtSurface.return_origin("BASE_APP"),
      iat: now.to_i,
      sub: subject,
      realm: "app",
      credential_id:,
      public_key:,
      user_handle:,
      backup_eligible:,
      sign_count:,
      version: 1,
    }
    JWT.encode(
      claims, BaseAppH3DevelopmentKeys.record_private_key, ClientAuthCredentialRecordVerifier::ALGORITHM,
      {
        typ: ClientAuthCredentialRecordVerifier::TOKEN_TYPE,
        kid: ClientAuthCredentialRecordVerifier::DEVELOPMENT_H3_KID,
      },
    )
  end
  public_class_method :issue
end
