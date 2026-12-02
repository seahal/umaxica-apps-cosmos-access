# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationOtpTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "an expired admission cannot issue or enqueue a sign-up code" do
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    email = "expired-signup@example.test"
    otp = BaseAppEmailRegistrationOtpOperation.new(ceremony:)
    deadline = binding.class.database_now
    binding.update_column(:curfew_at, deadline)

    [deadline, deadline + (1.0 / 1_000_000)].each do |decision_time|
      error = nil

      binding.class.stub(:database_now, decision_time) do
        assert_no_difference "ClientEmailCeremonyTransaction.count" do
          assert_no_enqueued_jobs do
            error = assert_raises(BaseAuthAdmissionCoordinator::Denied) { otp.issue(destination: email) }
          end
        end
      end

      assert_equal "expired_admission", error.code
    end
  end

  test "resend keeps the transaction and invalidates its previous delivery generation" do
    destination = "signup-#{SecureRandom.hex(8)}@example.test"
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    otp = BaseAppEmailRegistrationOtpOperation.new(ceremony:)
    initial = nil
    assert_enqueued_jobs 1 do
      initial = otp.issue(destination:)
    end

    initial_code = queued_signup_code

    assert_no_enqueued_jobs do
      assert_raises(EmailCeremonyOtp::ResendCoolingDown) { otp.issue(destination:) }
    end

    initial.update_column(:otp_issued_at, 31.seconds.ago)
    replacement = nil
    assert_enqueued_jobs 1 do
      replacement = otp.issue(destination:)
    end
    replacement_code = queued_signup_code
    expected_verification = {
      transaction_ref: initial.transaction_id,
      destination:,
    }
    if initial_code != replacement_code
      assert_raises(BaseAppEmailRegistrationOtpOperation::Refused) do
        otp.verify(**expected_verification, code: initial_code)
      end
    end

    proved_at = otp.verify(**expected_verification, code: replacement_code)

    assert_equal proved_at, replacement.reload.otp_consumed_at
    assert_predicate proved_at, :present?
    assert_raises(BaseAppEmailRegistrationOtpOperation::Refused) do
      otp.verify(**expected_verification, code: replacement_code)
    end
    assert_equal initial.transaction_id, replacement.transaction_id
    assert_not_equal initial.otp_generation, replacement.otp_generation
    assert_equal initial.otp_expires_at, replacement.otp_expires_at
  end

  test "sign-up permits three resends at the cooldown boundary and refuses the fourth" do
    destination = "signup-resend-#{SecureRandom.hex(8)}@example.test"
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    otp = BaseAppEmailRegistrationOtpOperation.new(ceremony:)
    transaction = otp.issue(destination:)
    issued_at = transaction.otp_issued_at

    1.upto(ContactOtpTimingValue::RESEND_LIMIT) do |resend_number|
      decision_time = issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * resend_number)

      ClientEmailCeremonyTransaction.stub(:database_now, decision_time) do
        assert_equal transaction, otp.issue(destination:)
      end

      assert_equal resend_number, transaction.reload.otp_resend_count
      assert_equal decision_time, transaction.otp_issued_at
    end

    assert_no_enqueued_jobs do
      ClientEmailCeremonyTransaction.stub(
        :database_now, issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * (ContactOtpTimingValue::RESEND_LIMIT + 1)),
      ) do
        assert_raises(EmailCeremonyOtp::ResendLimitReached) { otp.issue(destination:) }
      end
    end
    assert_equal ContactOtpTimingValue::RESEND_LIMIT, transaction.reload.otp_resend_count
  end

  test "the queued mailer delivers only the current generation to the test transport" do
    destination = "signup-#{SecureRandom.hex(8)}@example.test"
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    otp = BaseAppEmailRegistrationOtpOperation.new(ceremony:)
    initial = otp.issue(destination:)
    initial.update_column(:otp_issued_at, 31.seconds.ago)
    otp.issue(destination:)

    Email::App::OtpMailer.stub(:delivery_method, :test) do
      assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
        perform_enqueued_jobs(only: OtpMailDeliveryJob)
      end
    end

    assert_equal [destination], ActionMailer::Base.deliveries.last.to
  end

  test "cancellation refuses resend and suppresses queued delivery" do
    destination = "signup-#{SecureRandom.hex(8)}@example.test"
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    otp = BaseAppEmailRegistrationOtpOperation.new(ceremony:)
    otp.issue(destination:).update_column(:otp_issued_at, 31.seconds.ago)
    ceremony.cancel!

    assert_no_enqueued_jobs do
      assert_raises(BaseAppEmailRegistrationOtpOperation::Refused) { otp.issue(destination:) }
    end

    Email::App::OtpMailer.stub(:delivery_method, :test) do
      assert_no_difference -> { ActionMailer::Base.deliveries.size } do
        perform_enqueued_jobs(only: OtpMailDeliveryJob)
      end
    end
  end

  private

  def queued_signup_code
    job = enqueued_jobs.reverse.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
    mailer_options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
    OutboundSensitivePayload.decrypt_email_otp(mailer_options.fetch(:params).fetch(:encrypted_hotp_token))
  end
end
