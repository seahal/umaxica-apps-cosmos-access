# frozen_string_literal: true

require "test_helper"

class ClientAuthApiClientTest < ActiveSupport::TestCase
  test "settings enrollment distinguishes a permanent rejection from a retryable service failure" do
    [400, 503].each do |http_status|
      connection = Struct.new(:status) do
        def post(*, &) = Faraday::Response.new(status:)
      end.new(http_status)

      JumpRtSurface.stub(:return_origin, "https://www.example.test") do
        ClientAuthApiRequestJwt.stub(:issue, "signed request fixture") do
          OutboundHttp::Connection.stub(:build, connection) do
            response = ClientAuthApiClient.new.call(operation: "settings_passkey_candidate", attributes: {})
            expected = (http_status == 400) ? :invalid : :unavailable

            assert_equal expected, response.status
          end
        end
      end
    end
  end

  test "credential lookup uses the canonical HTTPS origin and logs only safe failure fields" do
    origin = "https://www.example.test"
    requests = [
      [->(*) { raise Faraday::TimeoutError, "private diagnostic" }, "timeout", nil, "Faraday::TimeoutError"],
      [->(*) { Faraday::Response.new(status: 503, body: "private response body") }, "http_status", 503, nil],
    ]
    requests.each do |post, reason, status, error_class|
      messages = []
      connection = Struct.new(:request) do
        def post(*, &) = request.call(*)
      end.new(post)
      build =
        lambda do |url:, require_https:, **|
          assert_equal "#{origin}/api/v0/client-authentication-proof", url
          assert require_https
          connection
        end

      JumpRtSurface.stub(:return_origin, origin) do
        ClientAuthApiRequestJwt.stub(:issue, "private request value") do
          client = ClientAuthApiClient.new(http: OutboundHttp::Connection)
          OutboundHttp::Connection.stub(:build, build) do
            Rails.logger.stub(:info, ->(message) { messages << message }) do
              result = client.call(operation: "credential_lookup", attributes: {})

              assert_predicate result, :unavailable?
              assert_equal reason, result.reason
            end
          end
        end
      end

      expected = { "reason" => reason, "destination" => "www.example.test:443" }
      expected["http_status"] = status if status
      expected["error_class"] = error_class if error_class

      assert_equal [{ "event" => "auth.client_proof.refused", "data" => expected }], messages.map { JSON.parse(it) }
    end
  end
end
