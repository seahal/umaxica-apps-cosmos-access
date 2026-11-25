# typed: false
# frozen_string_literal: true

require "fileutils"

class OutboundSmsProvidersFile
  public

  def send_message(to:, title:, body:)
    raise ArgumentError, "File SMS delivery requires development" unless Rails.env.development?
    raise ArgumentError, "Phone number is required" if to.blank?
    raise ArgumentError, "Message is required" if body.blank?

    directory = Rails.root.join("tmp/development-sms")
    FileUtils.mkdir_p(directory, mode: 0o700)
    File.chmod(0o700, directory)
    reference = SecureRandom.uuid
    File.open(directory.join("#{reference}.txt"), File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
      file.write(body)
    end
    OutboundProviderResponse.accepted(provider: :file, provider_reference: reference)
  end
end
