# typed: false
# frozen_string_literal: true

class BaseAppEmailRegistrationOtpOperation
  class Refused < StandardError; end

  class DeliveryUnavailable < StandardError; end

  def initialize(ceremony:)
    @ceremony = ceremony
  end

  public

  def current?(transaction_ref:, now:)
    transaction = requests.find_by(transaction_id: transaction_ref)
    transaction&.email_otp_deliverable?(generation: transaction.otp_generation, at: now)
  end

  def issue(destination:)
    destination = IdentifierBlindIndex.normalize_email(destination)
    raise Refused, "invalid registration address" unless destination&.bytesize&.between?(3, 254)

    transaction, code =
      with_live_admission do |binding, _parent, ceremony, now|
        next if block_given? && !yield(binding, ceremony, now)

        issue_locked(destination)
      end
    return unless transaction

    begin
      job = with_live_admission { deliver(transaction, destination, code) }
      raise ActiveJob::EnqueueError if job.enqueue_error
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      Rails.logger.info(JitLogEvent.format("email.signup_otp_delivery_refused", reason: "queue_unavailable"))
      raise DeliveryUnavailable, "signup email queue unavailable", cause: nil
    end
    transaction
  end

  def verify(transaction_ref:, destination:, code:)
    with_live_admission do
      transaction = requests.find_by!(transaction_id: transaction_ref)
      digest = IdentifierBlindIndex.bidx_for_email(destination, realm: "app")
      raise Refused, "signup destination mismatch" unless transaction.normalized_email_digest == digest

      verified =
        transaction.verify_email_otp!(
          code:, purpose: "sign_up", operation: "sign_up", actor_ref: @ceremony.authorization_transaction_ref,
          session_ref: @ceremony.sid_digest, candidate_ref: transaction.email_candidate_ref,
        ) do |valid|
          ClientOtpVerificationFailureBudget.new.verify!(
            purpose: :sign_up, channel: :email, destination_digest: digest, valid:,
          ) == :verified
        end
      raise Refused, "invalid or expired signup code" unless verified

      transaction.otp_consumed_at
    end
  end

  private

  def with_live_admission
    binding =
      OpBaseAppRecord.connected_to(role: :writing) do
        ClientAuthAdmissionBinding.includes(:authorization_transaction).find_by!(
          admitted_auth_ceremony_session_id: @ceremony.id,
        )
      end
    BaseAuthAdmissionCoordinator.with_live_authentication_admission!(
      binding:, ceremony_session_id: @ceremony.id,
    ) { |*context| yield(*context) }
  rescue BaseAuthAdmissionCoordinator::Denied => e
    raise if e.code == "expired_admission"

    raise Refused, "signup ceremony unavailable"
  end

  def requests
    ClientEmailCeremonyTransaction.where(
      operation: "sign_up", surface: "app", actor_ref: @ceremony.authorization_transaction_ref,
      session_ref: @ceremony.sid_digest,
    )
  end

  def issue_locked(destination)
    digest = IdentifierBlindIndex.bidx_for_email(destination, realm: "app")
    current = requests.order(id: :desc).first
    if current
      raise Refused, "signup resend unavailable" unless current.normalized_email_digest == digest

      return [current, current.reissue_email_otp!]
    end

    transaction = requests.create!(
      transaction_id: SecureRandom.uuid, grant_jti: SecureRandom.uuid,
      email_candidate_ref: PublicId.generate, normalized_email_digest: digest, expires_at: @ceremony.expires_at,
    )
    [transaction, transaction.issue_email_otp!(purpose: "sign_up")]
  end

  def deliver(transaction, destination, code)
    begin
      job = Email::App::OtpMailer.with(
        purpose: "sign_up", email_address: destination, public_id: transaction.email_candidate_ref,
        sign_up_flow_ref: transaction.email_candidate_ref, sign_up_email_transaction_ref: transaction.transaction_id,
        sign_up_email_otp_generation: transaction.otp_generation,
        encrypted_hotp_token: OutboundSensitivePayload.encrypt_email_otp(code),
      ).create.deliver_later
      return job if job
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      # Delivery may already have been scheduled; keep the issued generation and cooldown.
    end

    Rails.logger.info(JitLogEvent.format("email.signup_otp_delivery_refused", reason: "queue_unavailable"))
    raise DeliveryUnavailable, "signup email queue unavailable", cause: nil
  end
end
