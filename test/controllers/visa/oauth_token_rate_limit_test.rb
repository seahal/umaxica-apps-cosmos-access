# frozen_string_literal: true

require "test_helper"

class VisaOauthTokenRateLimitTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  COUNTER_FAILURES = [
    -> { },
    -> { 0 },
    -> { raise Umaxica::Valkey::Unavailable, "fixture counter error" },
  ].freeze

  class Counter
    def initialize(&result)
      @result = result
    end

    def increment(*) = @result.call
  end

  { "client" => "PUBLIC_VISA_SERVICE_URL", "operator" => "PUBLIC_VISA_STAFF_URL" }.each do |realm, host_key|
    test "Visa #{realm} refuses to redeem an authorization code when the counter is unavailable" do
      host! ENV.fetch(host_key)
      https!
      COUNTER_FAILURES.each do |counter_failure|
        with_token_counter(Counter.new(&counter_failure)) do
          post "/oauth/token", params: { grant_type: "authorization_code", code: "fixture-code" }

          assert_response :service_unavailable
          assert_equal({ "error" => "temporarily_unavailable" }, response.parsed_body)
          assert_includes response.headers.fetch("Cache-Control").split(/,\s*/), "no-store"
          assert_equal "no-cache", response.headers["Pragma"]
          assert_nil response.headers["Set-Cookie"]
          assert_nil response.headers["DPoP-Nonce"]
        end
      end
    end

    test "Visa #{realm} still returns 429 when the existing IP bucket is over its quota" do
      host! ENV.fetch(host_key)
      https!
      with_token_counter(Counter.new { 11 }) do
        post "/oauth/token", params: { grant_type: "authorization_code" },
                             headers: { "Accept" => "application/json" }

        assert_response :too_many_requests
        assert_equal "60", response.headers["Retry-After"]
      end
    end

    test "Visa #{realm} forwards a requested scope and returns temporary OAuth failures as 503" do
      host! ENV.fetch(host_key)
      https!
      result = OidcTokenExchangeCoordinator::Result.new(
        success: false,
        token_response: nil,
        error: "temporarily_unavailable",
        error_description: "token service is temporarily unavailable",
        access_expires_at: nil,
        refresh_expires_at: nil,
        dpop_nonce: nil,
      )
      arguments = nil
      coordinator =
        lambda do |**kwargs|
          arguments = kwargs
          result
        end

      with_token_counter(Counter.new { 1 }) do
        ApplicationService.stub(:call, coordinator) do
          post "/oauth/token", params: { grant_type: "refresh_token", scope: "openid" }
        end
      end

      assert_equal "openid", arguments.fetch(:scope)
      assert_response :service_unavailable
      assert_equal "temporarily_unavailable", response.parsed_body.fetch("error")
    end
  end

  private

  def with_token_counter(store, &)
    Rails.configuration.x.rate_limit.fetch(:store).with(store) do
      yield
    end
  end
end
