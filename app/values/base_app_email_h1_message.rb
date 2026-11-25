# typed: false
# frozen_string_literal: true

module BaseAppEmailH1Message
  TYPE = "base-app-email-h1+jws"
  TTL = 120

  def self.issue(email:, birthdate:, proved_at:, ceremony:, now: Time.current)
    issue_encrypted(
      birthdate:, ceremony:, now:, identity: { mth: "email", idf: email, prf: proved_at.to_i },
    )
  end

  def self.issue_google(principal:, **)
    issue_social(provider: "google", principal:, **)
  end

  def self.issue_social(provider:, principal:, birthdate:, ceremony:, now: Time.current)
    unless %w(google apple).include?(provider) &&
        principal.is_a?(ExternalAuthentication::VerifiedPrincipal) && principal.provider == provider &&
        principal.issuer == ExternalAuthentication::ProviderRegistry.fetch(provider).issuer
      raise ArgumentError, "a verified social principal is required"
    end

    issue_encrypted(
      birthdate:, ceremony:, now:,
      identity: {
        mth: provider,
        idf: principal.subject,
        prf: principal.verified_at.to_i,
        piss: principal.issuer,
        paud: principal.audience,
      },
    )
  end
  public_class_method :issue, :issue_google, :issue_social

  def self.issue_encrypted(birthdate:, ceremony:, now:, identity:)
    claims = {
      iss: JumpRtSurface.issuer_origin("AUTH_APP"),
      aud: JumpRtSurface.return_origin("BASE_APP"),
      iat: now.to_i,
      exp: now.to_i + TTL,
      jti: SecureRandom.uuid,
      cer: ceremony,
      bdt: birthdate.iso8601,
    }.merge(identity)
    encrypted = BaseAppH3Envelope.encrypt(
      JSON.generate(claims), recipient_key: BaseAppH3DevelopmentKeys.h1_recipient_public_key,
                             protected: BaseAppH3Envelope::H1_PROTECTED,
    )
    { h: encrypted, s: sign(encrypted) }
  end
  private_class_method :issue_encrypted

  def self.sign(encrypted)
    issuer_id = JitSecurityJwtRegistry.surface("AUTH_APP").id
    kid = JitSecurityJwtKeyring.active_kid(issuer_id)
    key = JitSecurityJwtKeyring.private_key_for(kid, issuer_id:)
    raise JitSecurityJwtRegistry::ConfigurationError, "Auth H1 signing key unavailable" unless key

    header = Base64.urlsafe_encode64(JSON.generate(alg: "PS256", typ: TYPE, kid:), padding: false)
    input = "#{header}.#{Base64.urlsafe_encode64(encrypted, padding: false)}"
    signature = key.sign_pss("SHA256", input, salt_length: :digest, mgf1_hash: "SHA256")
    "#{header}..#{Base64.urlsafe_encode64(signature, padding: false)}"
  end
  private_class_method :sign
end
