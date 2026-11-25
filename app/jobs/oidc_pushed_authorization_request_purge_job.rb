# typed: false
# frozen_string_literal: true

# Removes expired PAR payloads and retry receipts from their realm databases.
# Reads always enforce expiry; cleanup lag cannot extend a request_uri or receipt.
class OidcPushedAuthorizationRequestPurgeJob < ApplicationJob
  queue_as :retention

  PURGEABLE_MODELS = [
    ClientOidcPushedRequest,
    ClientOidcParReceipt,
    ClientOidcSignToggleReference,
    OperatorOidcPushedRequest,
    OperatorOidcParReceipt,
  ].freeze
  MAX_BATCHES_PER_MODEL = 20
  LAG_ALERT_AFTER = 2.minutes

  retry_on ActiveRecord::ActiveRecordError, wait: 5.seconds, attempts: 3

  public

  def perform(batch_size: 1_000)
    raise ArgumentError, "batch_size must be positive" unless batch_size.is_a?(Integer) && batch_size.positive?

    PURGEABLE_MODELS.each do |model|
      purge_model(model, batch_size:)
      alert_if_lagging(model)
    end
  end

  private

  def purge_model(model, batch_size:)
    ActiveRecord::Base.connected_to(role: :writing) do
      MAX_BATCHES_PER_MODEL.times do
        deleted =
          model.transaction do
            ids = model.where("expires_at <= clock_timestamp()")
              .order(:expires_at)
              .limit(batch_size)
              .lock("FOR UPDATE SKIP LOCKED")
              .pluck(model.primary_key)
            ids.empty? ? 0 : model.where(model.primary_key => ids).delete_all
          end
        break if deleted.to_i < batch_size
      end
    end
  end

  def alert_if_lagging(model)
    oldest_expiry = model.where("expires_at <= clock_timestamp()").order(:expires_at).limit(1).pick(:expires_at)
    return if oldest_expiry.nil?

    lag_seconds = (model.database_now - oldest_expiry).to_i
    return if lag_seconds <= LAG_ALERT_AFTER.to_i

    Rails.logger.error(
      JitLogEvent.format(
        "oidc.par.cleanup_lag", model: model.name, lag_seconds:, alert_after_seconds: LAG_ALERT_AFTER.to_i,
      ),
    )
  end
end
