# frozen_string_literal: true

class ClientOidcPushedRequest < OpBaseAppRecord
  self.primary_key = :reference_digest

  validates :issuer, :redirect_uri, :scope, :expires_at, presence: true
  validates :state, :nonce, exclusion: { in: [nil] }
  validates :realm, length: { is: 3 }, inclusion: { in: %w(app) }
  validates :client_id, presence: true, length: { maximum: 64 }
  validates :dpop_jkt, exclusion: { in: [nil] }, length: { maximum: 43 }, format: { with: /\A(?:[A-Za-z0-9_-]{43})?\z/ }
  validates :code_challenge, presence: true, length: { is: 43 }
  validates :code_challenge_method, length: { maximum: 8 }, inclusion: { in: %w(S256) }
  validates :prompt, presence: true, length: { maximum: 16 }
  validates :max_age, numericality: { only_integer: true, greater_than_or_equal_to: -1 }
  validates :entry_intent, length: { maximum: 8 }, inclusion: { in: %w(omitted sign_in sign_up) }

  scope :active_at, ->(time) { where(arel_table[:expires_at].gt(time)) }
end
