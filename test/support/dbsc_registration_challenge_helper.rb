# frozen_string_literal: true

module DbscRegistrationChallengeHelper
  private

  def dbsc_registration_value(root)
    "#{root.public_id}.#{SecureRandom.urlsafe_base64(32)}"
  end

  def stage_dbsc_registration(root, expires_at: DbscProofVerifier::CHALLENGE_TTL.from_now)
    value = dbsc_registration_value(root)
    root.dbsc_challenges.create!(
      purpose: "registration", challenge: OpenSSL::Digest::SHA256.hexdigest(value), expires_at: expires_at,
    )
    value
  end
end
