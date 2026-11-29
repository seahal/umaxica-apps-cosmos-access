# typed: false
# frozen_string_literal: true

class TotpCeremonyTransactionPurgeJob < ApplicationJob
  queue_as :retention

  public

  def perform
    OpBaseAppRecord.connected_to(role: :writing) do
      ClientFirstTotpEnrollment.where(expires_at: ..OpBaseAppRecord.database_now).in_batches.delete_all
    end
    IdentityTotpCeremonyTransactionPurger.new.call
  end
end
