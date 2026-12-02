# typed: false
# frozen_string_literal: true

class BaseAppTelephoneRegistrationOtpOperation
  class Refused < StandardError; end

  class DeliveryUnavailable < StandardError; end

  def initialize(ceremony:)
    @ceremony = ceremony
  end

  public

  def current?(transaction_ref:, now:)
    transaction = requests.find_by(transaction_id: transaction_ref)
    transaction&.telephone_otp_deliverable?(generation: transaction.otp_generation, at: now)
  end

  def issue(destination:)
    destination = IdentifierBlindIndex.normalize_telephone(destination)
    raise Refused, "invalid registration number" unless destination

    transaction, code = with_live_admission { issue_locked(destination) }
    with_live_admission do
      result = OtpTelephoneAdapter.new(surface: "app").deliver(
        record: Contact.new(destination), otp_code: code, purpose: "sign_up",
        sign_up_flow_ref: transaction.telephone_candidate_ref,
        sign_up_telephone_transaction_ref: transaction.transaction_id,
        sign_up_telephone_otp_generation: transaction.otp_generation,
      )
      raise DeliveryUnavailable, "signup SMS queue unavailable" unless result.accepted?
    end

    transaction
  rescue ActiveJob::EnqueueError, SolidQueue::Job::EnqueueError
    raise DeliveryUnavailable, "signup SMS queue unavailable", cause: nil
  end

  def verify(transaction_ref:, destination:, code:)
    with_live_admission do
      transaction = requests.find_by!(transaction_id: transaction_ref)
      digest = IdentifierBlindIndex.bidx_for_telephone(destination, realm: "app")
      raise Refused, "signup destination mismatch" unless digest == transaction.normalized_number_digest

      verified =
        transaction.verify_telephone_otp!(
          code:, purpose: "sign_up", operation: "sign_up", actor_ref: @ceremony.authorization_transaction_ref,
          session_ref: @ceremony.sid_digest, candidate_ref: transaction.telephone_candidate_ref,
        ) do |valid|
          ClientOtpVerificationFailureBudget.new.verify!(
            purpose: :sign_up, channel: :telephone, destination_digest: digest, valid:,
          ) == :verified
        end
      raise Refused, "invalid or expired signup code" unless verified

      transaction.otp_consumed_at
    end
  end

  private

  Contact = Data.define(:number)
  private_constant :Contact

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

    raise Refused, "signup ceremony unavailable"
  end

  def requests
    ClientTelephoneCeremonyTransaction.where(
      operation: "sign_up", surface: "app", actor_ref: @ceremony.authorization_transaction_ref,
      session_ref: @ceremony.sid_digest,
    )
  end

  def issue_locked(destination)
    digest = IdentifierBlindIndex.bidx_for_telephone(destination, realm: "app")
    current = requests.order(id: :desc).first
    if current
      unless current.normalized_number_digest == digest
        raise Refused, "signup resend unavailable"
      end

      return [current, current.reissue_telephone_otp!]
    end

    transaction = requests.create!(
      transaction_id: SecureRandom.uuid, grant_jti: SecureRandom.uuid,
      telephone_candidate_ref: PublicId.generate, normalized_number_digest: digest, expires_at: @ceremony.expires_at,
    )
    [transaction, transaction.issue_telephone_otp!(purpose: "sign_up")]
  end
end
