# frozen_string_literal: true

class BaseSignInReservationExpiryJob < ApplicationJob
  queue_as :retention

  public

  def perform
    BaseSignInReservationWriter::REALMS.each do |realm, models|
      writer = BaseSignInReservationWriter.new(realm:)
      models.record.connected_to(role: :writing) do
        now = models.reservation.database_now
        models.reservation.where(state: "pending").where(models.reservation.arel_table[:deadline_at].lteq(now))
          .find_each { |attempt| writer.expire!(reference: attempt.public_id) }
        models.credential.where(expires_at: ..now).in_batches.delete_all
      end
    end
  end
end
