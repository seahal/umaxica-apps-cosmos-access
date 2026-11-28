# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationPasskeysControllerTest < ActionDispatch::IntegrationTest
  test "passkey enrollment requires a browser-bound registration" do
    host! Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
    https!
    get "/sign/up/requirements/email/birthdate",
        headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    assert_response :bad_request
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_nil response.headers["Location"]
  end
end
