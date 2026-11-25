# typed: false
# frozen_string_literal: true

require "digest"

module OidcAuthorizationCodeIssuance
  extend ActiveSupport::Concern

  class LifetimeExhausted < StandardError; end

  class_methods do
    def issue!(transaction:, root:, now:)
      expires_at = [now + 60.seconds, transaction.expires_at, transaction.login_challenge_expires_at,
                    root.absolute_session_expiry,].min
      raise LifetimeExhausted unless expires_at > now

      raw_code = SecureRandom.urlsafe_base64(32)
      create!(
        transaction_id: transaction.id, code_digest: Digest::SHA256.digest(raw_code), issued_at: now, expires_at:,
      )
      [raw_code, expires_at]
    end
    public :issue!
  end
end
