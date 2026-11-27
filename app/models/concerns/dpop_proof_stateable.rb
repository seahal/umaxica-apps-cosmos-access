# typed: false
# frozen_string_literal: true

module DpopProofStateable
  extend ActiveSupport::Concern

  TTL_SECONDS = 300
  NONCE_TTL_SECONDS = 60

  class_methods do
    def record_jti!(jti:, jkt:, htm:, htu:, now: Time.current)
      return false if jti.blank?

      ActiveRecord::Base.connected_to(role: :writing) do
        create!(
          jti: jti,
          jkt: jkt,
          htm: htm,
          htu: htu,
          seen_at: now,
          expires_at: now + TTL_SECONDS.seconds,
        )
      end
      true
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      false
    end

    def issue_nonce!(jkt:, htm:, htu:, now: nil)
      nonce = SecureRandom.urlsafe_base64(32)
      ActiveRecord::Base.connected_to(role: :writing) do
        decision_time = now || database_now
        create!(
          nonce: nonce, jkt: jkt.to_s, htm: htm.to_s.upcase, htu: htu.to_s,
          seen_at: decision_time, expires_at: decision_time + NONCE_TTL_SECONDS.seconds,
        )
      end
      nonce
    end

    # Reports whether consume_nonce! would succeed now, without spending the nonce.
    def nonce_usable?(nonce, jkt:, htm:, htu:, now: nil)
      return false if nonce.blank?

      ActiveRecord::Base.connected_to(role: :writing) do
        active_at(now || database_now).exists?(
          nonce: nonce, nonce_used_at: nil, jkt: jkt.to_s, htm: htm.to_s.upcase, htu: htu.to_s,
        )
      end
    end

    def consume_nonce!(nonce, jkt:, htm:, htu:, now: nil)
      return false if nonce.blank?

      ActiveRecord::Base.connected_to(role: :writing) do
        transaction do
          decision_time = now || database_now
          state = active_at(decision_time).lock.find_by(
            nonce: nonce, nonce_used_at: nil, jkt: jkt.to_s, htm: htm.to_s.upcase, htu: htu.to_s,
          )
          if state
            decision_time = now || database_now
            next false unless state.nonce_used_at.nil? && state.expires_at > decision_time

            state.update!(nonce_used_at: decision_time, updated_at: decision_time)
            true
          else
            false
          end
        end
      end
    end
  end
end
