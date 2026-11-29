# frozen_string_literal: true

require "test_helper"

class SignOtpCeremonyTest < ActiveSupport::TestCase
  [
    [ClientEmailCeremonyTransaction, :email],
    [ClientTelephoneCeremonyTransaction, :telephone],
  ].product(
    [%w(sign_up sign_up), %w(sign_in sign_in), %w(registration credential_registration)],
  ).each do |(model, channel), (operation, purpose)|
    { immediately_before: -1, at: 0, immediately_after: 1 }.each do |boundary, offset|
      test "#{channel} #{purpose} proof #{boundary} ten-minute expiry uses the nearest microsecond" do
        candidate_key = (channel == :email) ? :email_candidate_ref : :telephone_candidate_ref
        now = model.database_now
        transaction = model.create_transaction!(
          :actor_ref => "original-actor", :session_ref => "original-browser", :operation => operation,
          candidate_key => "original-candidate", :expires_at => now + 15.minutes,
        )
        code =
          model.stub(:database_now, now) do
            if channel == :email
              transaction.issue_email_otp!(purpose:)
            else
              transaction.issue_telephone_otp!(purpose:)
            end
          end
        original = transaction.reload.attributes

        assert_match(/\A[0-9]{6}\z/, code)
        assert_match(/\A[0-9a-f-]{36}\z/, transaction.otp_generation)
        assert_equal now + 10.minutes, transaction.otp_expires_at
        binding = {
          code: code,
          purpose:,
          actor_ref: "original-actor",
          session_ref: "original-browser",
          operation:,
          candidate_ref: "original-candidate",
        }
        verified =
          model.stub(:database_now, transaction.otp_expires_at + Rational(offset, 1_000_000)) do
            if channel == :email
              transaction.verify_email_otp!(**binding)
            else
              transaction.verify_telephone_otp!(**binding)
            end
          end

        assert_equal offset.negative?, verified
        if offset >= 0
          assert_withheld("Expired proof must remain unchanged") { original == transaction.reload.attributes }
        end
      end
    end
  end
end
