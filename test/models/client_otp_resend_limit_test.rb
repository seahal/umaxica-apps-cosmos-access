# frozen_string_literal: true

require "test_helper"

class ClientOtpResendLimitTest < ActiveSupport::TestCase
  [
    [:email, ClientEmailCeremonyTransaction],
    [:telephone, ClientTelephoneCeremonyTransaction],
  ].each do |channel, model|
    test "#{channel} allows three resends at the cooldown boundary and refuses the fourth" do
      transaction = create_transaction(channel, model)
      original_issued_at = transaction.otp_issued_at

      model.stub(:database_now, original_issued_at + ContactOtpTimingValue::SEND_COOLDOWN - Rational(1, 1_000_000)) do
        assert_raises(resend_cooling_down(channel)) { reissue(channel, transaction) }
      end
      assert_equal 0, transaction.reload.otp_resend_count

      1.upto(ContactOtpTimingValue::RESEND_LIMIT) do |resend_number|
        decision_time = original_issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * resend_number)
        model.stub(:database_now, decision_time) { reissue(channel, transaction) }
        transaction.reload

        assert_equal resend_number, transaction.otp_resend_count
        assert_equal decision_time, transaction.otp_issued_at
      end

      original = transaction.reload.attributes

      model.stub(:database_now, original_issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * 4)) do
        assert_raises(resend_limit_error(channel)) { reissue(channel, transaction) }
      end
      assert_equal original, transaction.reload.attributes
    end

    test "#{channel} resends do not clear the destination verification failure budget" do
      transaction = create_transaction(channel, model)
      5.times do
        ClientOtpVerificationFailureBudget.new.verify!(
          purpose: :sign_up, channel:, destination_digest: "a" * 64, valid: false,
        )
      end
      before = ClientOtpVerificationFailure.find_by!(
        purpose: "sign_up", channel: channel.to_s, destination_digest: "a" * 64,
      ).attributes
      decision_time = transaction.otp_issued_at + ContactOtpTimingValue::SEND_COOLDOWN

      model.stub(:database_now, decision_time) { reissue(channel, transaction) }

      after = ClientOtpVerificationFailure.find_by!(
        purpose: "sign_up", channel: channel.to_s, destination_digest: "a" * 64,
      ).attributes

      assert_equal before, after
    end
  end

  private

  def create_transaction(channel, model)
    attributes = {
      actor_ref: "resend-actor",
      session_ref: "resend-browser",
      operation: "sign_up",
      expires_at: model.database_now + 15.minutes,
    }
    attributes[(channel == :email) ? :email_candidate_ref : :telephone_candidate_ref] = "resend-candidate"
    transaction = model.create_transaction!(**attributes)
    (channel == :email) ? transaction.issue_email_otp!(purpose: "sign_up") :
      transaction.issue_telephone_otp!(purpose: "sign_up")
    transaction.reload
  end

  def reissue(channel, transaction)
    (channel == :email) ? transaction.reissue_email_otp! : transaction.reissue_telephone_otp!
  end

  def resend_limit_error(channel)
    (channel == :email) ? EmailCeremonyOtp::ResendLimitReached : TelephoneCeremonyOtp::ResendLimitReached
  end

  def resend_cooling_down(channel)
    (channel == :email) ? EmailCeremonyOtp::ResendCoolingDown : TelephoneCeremonyOtp::ResendCoolingDown
  end
end
