# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class BaseAppEmailSignInOtpTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "an expired admission cannot issue or enqueue a sign-in code" do
    binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    email = "expired-login@example.test"
    contact_ref = PublicId.generate
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      raise ArgumentError unless operation == "email_authentication_lookup" && attributes.fetch(:email) == email

      ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: { "contact_ref" => contact_ref })
    end
    otp = BaseAppEmailSignInOtpOperation.new(ceremony:, api:)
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

  test "only an eligible contact is sent a code and the code is consumed once" do
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    email = "fixture-#{SecureRandom.hex(8)}@example.test"
    contact_ref = PublicId.generate
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      raise ArgumentError unless operation == "email_authentication_lookup" && attributes.fetch(:email) == email

      ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: { "contact_ref" => contact_ref })
    end
    otp = BaseAppEmailSignInOtpOperation.new(ceremony:, api:)
    transaction_ref = nil
    assert_enqueued_jobs(1, only: OtpMailDeliveryJob) { transaction_ref = otp.issue(destination: email) }
    job = enqueued_jobs.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
    options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
    code = OutboundSensitivePayload.decrypt_email_otp(options.fetch(:params).fetch(:encrypted_hotp_token))
    proof = otp.confirm(transaction_ref:, destination: email, code:)

    assert_equal contact_ref, proof.first
    assert_kind_of Integer, proof.last
    assert_nil otp.confirm(transaction_ref:, destination: email, code:)
  end

  test "sign-in permits three resends at the cooldown boundary and refuses the fourth" do
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    email = "resend-login-#{SecureRandom.hex(8)}@example.test"
    contact_ref = PublicId.generate
    lookup = ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: { "contact_ref" => contact_ref })
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      raise ArgumentError unless operation == "email_authentication_lookup" && attributes.fetch(:email) == email

      lookup
    end
    otp = BaseAppEmailSignInOtpOperation.new(ceremony:, api:)
    transaction_ref = otp.issue(destination: email)
    transaction = ClientEmailCeremonyTransaction.find_by!(transaction_id: transaction_ref)
    issued_at = transaction.otp_issued_at

    1.upto(ContactOtpTimingValue::RESEND_LIMIT) do |resend_number|
      decision_time = issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * resend_number)

      ClientEmailCeremonyTransaction.stub(:database_now, decision_time) do
        assert_equal transaction_ref, otp.issue(destination: email)
      end

      assert_equal resend_number, transaction.reload.otp_resend_count
      assert_equal decision_time, transaction.otp_issued_at
    end

    assert_no_enqueued_jobs do
      ClientEmailCeremonyTransaction.stub(
        :database_now, issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * (ContactOtpTimingValue::RESEND_LIMIT + 1)),
      ) do
        assert_raises(EmailCeremonyOtp::ResendLimitReached) { otp.issue(destination: email) }
      end
    end
    assert_equal ContactOtpTimingValue::RESEND_LIMIT, transaction.reload.otp_resend_count
  end

  test "an unknown address goes through the same queue but never receives mail" do
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    email = "fixture-#{SecureRandom.hex(8)}@example.test"
    lookup = ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: { "result" => "not_active" })
    api = Minitest::Mock.new
    2.times { api.expect(:call, lookup, operation: "email_authentication_lookup", attributes: { email: }) }

    ClientAuthApiClient.stub(:new, -> { api }) do
      assert_no_difference -> { ActionMailer::Base.deliveries.size } do
        assert_performed_jobs(1, only: OtpMailDeliveryJob) do
          BaseAppEmailSignInOtpOperation.new(ceremony:, api:).issue(destination: email)
        end
      end
    end
    api.verify
  end

  test "a verified email lookup delivers a file whose code can be used once to sign in" do
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    email = "known-login@example.test"
    contact_ref = PublicId.generate
    lookup = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil, claims: { "result" => "deliverable", "contact_ref" => contact_ref },
    )
    api = Minitest::Mock.new
    2.times { api.expect(:call, lookup, operation: "email_authentication_lookup", attributes: { email: }) }
    otp = BaseAppEmailSignInOtpOperation.new(ceremony:, api:)

    Dir.mktmpdir do |directory|
      transaction_ref = nil
      Email::App::OtpMailer.stub(:delivery_method, :file) do
        Email::App::OtpMailer.stub(:file_settings, { location: directory }) do
          ClientAuthApiClient.stub(:new, -> { api }) do
            assert_performed_jobs(1, only: OtpMailDeliveryJob) { transaction_ref = otp.issue(destination: email) }
          end
        end
      end

      files = Dir.glob(File.join(directory, "*"))

      assert_equal 1, files.size
      message = Mail.read(files.first)

      assert_equal [email], message.to
      code = message.text_part.decoded[/Pass Code:\s+(\d+)/, 1]

      assert_predicate code, :present?
      assert_equal contact_ref, otp.confirm(transaction_ref:, destination: email, code:).first
      assert_nil otp.confirm(transaction_ref:, destination: email, code:)
    end
    api.verify
  end

  test "a cancelled email sign-in cannot deliver or confirm even after a fresh challenge starts" do
    _binding, ceremony, = AuthAdmissionTestFactory.admit!(intent: "sign_in")
    email = "fixture-#{SecureRandom.hex(8)}@example.test"
    contact_ref = PublicId.generate
    lookup = ClientAuthApiClient::Result.new(status: :verified, reason: nil, claims: { "contact_ref" => contact_ref })
    api = Object.new
    api.define_singleton_method(:call) { |**| lookup }
    otp = BaseAppEmailSignInOtpOperation.new(ceremony:, api:)
    old_ref = otp.issue(destination: email)
    old_job = enqueued_jobs.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
    options = ActiveJob::Arguments.deserialize(old_job.fetch(:args)).last.fetch(:params)
    code = OutboundSensitivePayload.decrypt_email_otp(options.fetch(:encrypted_hotp_token))
    binding = AuthEmailOtpDeliveryBindingValue.for(
      purpose: options.fetch(:purpose), auth_ceremony_session_ref: options.fetch(:auth_ceremony_session_ref),
      auth_email_otp_generation: options.fetch(:auth_email_otp_generation),
    )

    assert otp.cancel(transaction_ref: old_ref)
    old_transaction = ClientEmailCeremonyTransaction.find_by!(transaction_id: old_ref)
    assert_raises(EmailCeremonyOtp::ResendCoolingDown) { otp.issue(destination: email) }
    replacement_ref =
      ClientEmailCeremonyTransaction.stub(:database_now, old_transaction.otp_issued_at + 31.seconds) do
        otp.issue(destination: email)
      end

    assert_not_equal old_ref, replacement_ref
    assert_nil otp.confirm(transaction_ref: old_ref, destination: email, code:)
    log_events = []

    Rails.logger.stub(:info, ->(event) { log_events << event }) do
      assert_not EmailSignInOtpDeliveryGuard.call(binding:, destination: email, code:) { flunk("cancelled OTP sent") }
    end
    event = JSON.parse(log_events.fetch(0))

    assert_equal "auth.email_otp.delivery_suppressed", event.fetch("event")
    assert_equal({ "reason" => "challenge_not_deliverable" }, event.fetch("data"))
    assert_not_includes log_events.join, email
    assert_not_includes log_events.join, code
    assert_not_includes log_events.join, binding.auth_email_otp_generation
  end
end
