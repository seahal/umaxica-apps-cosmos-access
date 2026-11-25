# frozen_string_literal: true

class ClientOidcSessionResolution < OpBaseAppRecord
  validates :transaction_id, :admission_binding_id, :expires_at, presence: true
  validates :subject_public_id, presence: true, length: { is: 21 },
                                format: { with: /\A[A-Za-z0-9_-]{21}\z/ }
  validates :result_generation, numericality: { only_integer: true, greater_than: 0 }
  validates :status, length: { maximum: 9 }, inclusion: { in: %w(pending resolved cancelled expired) }

  class << self
    public

    # Shared by App issuance and Governance revocation on the App writer.
    def lock_subject!(subject)
      high, low = Digest::SHA256.digest("oidc-session-resolution:app:#{subject}").unpack("l>l>")
      connection_pool.with_connection do |connection|
        connection.execute("DO $$ BEGIN PERFORM pg_advisory_xact_lock(#{high}, #{low}); END $$")
      end
    end

    def superseded?(transaction:, binding:)
      transaction.canceled? && exists?(
        transaction_id: transaction.id, admission_binding_id: binding.id, status: "cancelled",
      )
    end
  end

  public

  # The finalizer holds the subject lock and owns the transaction for both rows.
  def supersede!
    authorization = ClientOidcAuthorizationTransaction.lock.find(transaction_id)
    lock!
    raise ArgumentError, "session selection is no longer pending" unless status == "pending"

    authorization.cancel_for_replaced_resolution! unless authorization.canceled?
    update!(status: "cancelled")
  end
end
