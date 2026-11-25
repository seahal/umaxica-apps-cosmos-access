# frozen_string_literal: true

require "net/http"
require "faraday"

module RailsE2eHttpDenyTransport
  class ExternalCommunicationError < StandardError; end
end

# No provider simulation: an attempted outbound request is an explicit error.
module RailsE2eNetHttpDenyTransport
  private

  # Net::HTTP.get/start opens the socket before request(), so deny at connection time.
  def connect
    raise RailsE2eHttpDenyTransport::ExternalCommunicationError,
          "Rails browser E2E forbids outbound Net::HTTP"
  end
end

Net::HTTP.prepend(RailsE2eNetHttpDenyTransport)

module RailsE2eFaradayDenyTransport
  def run_request(method, url, ...)
    allowed = defined?(RailsE2eClientAuthApiFake::Connection) &&
      instance_of?(RailsE2eClientAuthApiFake::Connection) &&
      adapter&.klass == RailsE2eClientAuthApiFake::Adapter &&
      RailsE2eClientAuthApiFake.allowed_request?(method, url)
    unless allowed
      raise RailsE2eHttpDenyTransport::ExternalCommunicationError,
            "Rails browser E2E forbids outbound Faraday requests"
    end

    super
  end
end

Faraday::Connection.prepend(RailsE2eFaradayDenyTransport)
