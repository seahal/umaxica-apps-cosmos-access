# typed: false
# frozen_string_literal: true

class BaseAppEmailSignInOtpOperation
  class Refused < StandardError; end

  class Unavailable < StandardError; end

  def initialize(ceremony:, api: ClientAuthApiClient.new)
    @ceremony = ceremony
    @api = api
  end

  public

  def issue(destination:)
    email = IdentifierBlindIndex.normalize_email(destination)
    raise Refused unless email&.bytesize&.between?(3, 254)

    lookup = @api.call(operation: "email_authentication_lookup", attributes: { email: })
    raise Unavailable unless lookup.verified?

    contact_ref = lookup.claims["contact_ref"]
    transaction, code = with_live_admission { issue_locked(email, contact_ref) }
    # Use the same queue round trip for every address. The delivery guard rechecks the contact before SMTP.
    begin
      job = with_live_admission { enqueue(transaction, email, code) }
      log_delivery_failure if job&.enqueue_error
    rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
      log_delivery_failure
    end
    transaction.transaction_id
  end

  def confirm(transaction_ref:, destination:, code:)
    with_live_admission do
      transaction = requests.find_by!(transaction_id: transaction_ref)
      digest = IdentifierBlindIndex.bidx_for_email(destination, realm: "app")
      raise Refused unless digest && transaction.normalized_email_digest == digest

      verified =
        transaction.verify_email_otp!(
          code:, purpose: "sign_in", operation: "sign_in", actor_ref: @ceremony.authorization_transaction_ref,
          session_ref: @ceremony.sid_digest, candidate_ref: transaction.email_candidate_ref,
        ) do |valid|
          ClientOtpVerificationFailureBudget.new.verify!(
            purpose: :authentication, channel: :email, destination_digest: digest, valid:,
          ) == :verified
        end
      next unless verified

      [transaction.email_candidate_ref, transaction.otp_consumed_at.to_i]
    end
  end

  def cancel(transaction_ref:)
    with_live_admission do
      requests.find_by!(transaction_id: transaction_ref).cancel_email_otp!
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
    ) { yield }
  rescue BaseAuthAdmissionCoordinator::Denied => e
    raise if e.code == "expired_admission"

    raise Refused
  end

  def requests
    ClientEmailCeremonyTransaction.where(
      operation: "sign_in", surface: "app", actor_ref: @ceremony.authorization_transaction_ref,
      session_ref: @ceremony.sid_digest,
    )
  end

  def issue_locked(email, contact_ref)
    digest = IdentifierBlindIndex.bidx_for_email(email, realm: "app")
    now = ClientEmailCeremonyTransaction.database_now
    current = requests.where(otp_cancelled_at: nil).order(id: :desc).first
    if current
      raise Refused unless current.normalized_email_digest == digest &&
        current.updated_at <= ContactOtpTimingValue::SEND_COOLDOWN.ago(now) &&
        (!contact_ref || current.email_candidate_ref == contact_ref)

      return [current, current.reissue_email_otp!]
    end

    transaction = requests.create!(
      transaction_id: SecureRandom.uuid, grant_jti: SecureRandom.uuid,
      email_candidate_ref: contact_ref || PublicId.generate, normalized_email_digest: digest,
      expires_at: @ceremony.expires_at,
    )
    [transaction, transaction.issue_email_otp!(purpose: "sign_in")]
  end

  def enqueue(transaction, email, code)
    job = Email::App::OtpMailer.with(
      purpose: "sign_in", email_address: email, public_id: transaction.email_candidate_ref,
      auth_ceremony_session_ref: @ceremony.id.to_s, auth_email_otp_generation: transaction.otp_generation,
      encrypted_hotp_token: OutboundSensitivePayload.encrypt_email_otp(code),
    ).create.deliver_later
    log_delivery_failure unless job
    job
  rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
    log_delivery_failure
  end

  def log_delivery_failure
    Rails.logger.warn(JitLogEvent.format("auth.email_otp.delivery_failed", reason: "queue_unavailable"))
  end
end
