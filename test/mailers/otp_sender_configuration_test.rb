# frozen_string_literal: true

require "test_helper"

class OtpSenderConfigurationTest < ActiveSupport::TestCase
  test "App and Org OTP messages use their configured sender" do
    params = {
      email_address: "recipient@example.com",
      encrypted_hotp_token: OutboundSensitivePayload.encrypt_email_otp("123456"),
    }
    {
      "SMTP_FROM_ADDRESS_APP_OTP" => Email::App::OtpMailer,
      "SMTP_FROM_ADDRESS_ORG_OTP" => Email::Org::OtpMailer,
    }.each do |name, mailer|
      sender = "#{name.downcase.tr("_", "-")}@example.com"
      previous = ENV.fetch(name)
      begin
        ENV[name] = sender

        assert_equal [sender], mailer.with(**params).create.message.from

        ENV.delete(name)

        assert_raises(KeyError) { mailer.with(**params).create.message }
      ensure
        ENV[name] = previous
      end
    end
  end

  test "boot configuration rejects missing and invalid OTP senders" do
    %w(SMTP_FROM_ADDRESS_APP_OTP SMTP_FROM_ADDRESS_ORG_OTP).each do |name|
      missing = ENV.to_h.except(name)
      invalid = ENV.to_h.merge(name => "Sender <otp@example.com>")

      assert_raises(KeyError) { AppConfigLoader.load!(env: missing) }
      error = assert_raises(ArgumentError) { AppConfigLoader.load!(env: invalid) }

      assert_equal "#{name} must be an email address", error.message
    end
  end
end
