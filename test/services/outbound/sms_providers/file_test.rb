# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class OutboundSmsProvidersFileTest < ActiveSupport::TestCase
  test "development writes the body to a private file outside public assets" do
    Dir.mktmpdir do |root|
      Rails.stub(:root, Pathname.new(root)) do
        Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("development")) do
          result = OutboundSmsProvidersFile.new.send_message(to: "+12025550100", title: nil, body: "Test message")
          directory = Rails.root.join("tmp/development-sms")
          file = directory.join("#{result.provider_reference}.txt")

          assert_equal "file", result.provider
          assert_equal "Test message", file.read
          assert_equal 0o700, directory.stat.mode & 0o777
          assert_equal 0o600, file.stat.mode & 0o777
        end
      end
    end
  end

  test "file delivery refuses other environments" do
    assert_raises(ArgumentError) do
      OutboundSmsProvidersFile.new.send_message(to: "+12025550100", title: nil, body: "Test message")
    end
  end
end
