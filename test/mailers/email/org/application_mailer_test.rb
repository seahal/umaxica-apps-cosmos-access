# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

class Email::Org::ApplicationMailerTest < ActionMailer::TestCase
  test "leaves the sender to the concrete mailer" do
    assert_nil Email::Org::ApplicationMailer.default[:from]
  end
end
