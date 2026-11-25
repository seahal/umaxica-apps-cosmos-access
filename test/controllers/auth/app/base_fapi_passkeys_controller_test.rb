# typed: false
# frozen_string_literal: true

require "test_helper"

class Auth::App::BaseFapiPasskeysControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
  end

  test "does not render a credential ceremony without an admitted browser binding" do
    get new_auth_app_sign_in_passkey_path, headers: navigation_headers

    assert_response :gone
    assert_equal "text/plain", response.media_type
    assert_equal "この操作はできません", response.body
    assert_nil response.location
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal "no-referrer", response.headers.fetch("Referrer-Policy")
    assert_not_includes response.body, "<script"
  end

  test "rejects speculative passkey page navigation before issuing a challenge" do
    get new_auth_app_sign_in_passkey_path, headers: navigation_headers.merge("Sec-Purpose" => "prefetch")

    assert_response :bad_request
    assert_not_includes response.body, "<script"
    assert_not response.headers["Set-Cookie"].to_s.match?(/auth_sid=/)
  end

  test "keeps the pre-split passkey paths and helper names" do
    assert_equal "/sign/in/passkey/new", new_auth_app_sign_in_passkey_path
    assert_equal "/sign/in/passkey/options", auth_app_sign_in_passkey_options_path
    assert_equal "/sign/in/passkey/verification", auth_app_sign_in_passkey_verification_path

    post auth_app_sign_in_passkey_options_path, headers: { "Accept" => "application/json" }

    assert_response :gone

    post auth_app_sign_in_passkey_verification_path

    assert_response :gone
  end

  test "the existing Org paths require an Org admission" do
    host! ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    get new_auth_org_sign_in_passkey_path, headers: navigation_headers

    assert_response :bad_request
    assert_not_includes response.body, "<script"

    post auth_org_sign_in_passkey_options_path, headers: { "Accept" => "application/json" }

    assert_response :bad_request

    post auth_org_sign_in_passkey_verification_path

    assert_response :bad_request
  end

  test "keeps the Auth App worker retirement URL" do
    assert_equal "/service-worker", auth_app_pwa_service_worker_path
    get auth_app_pwa_service_worker_path

    assert_response :success
    assert_includes response.body, "unregister"
  end

  test "cancellation refuses a request without an admitted ceremony" do
    post auth_app_sign_cancellation_path

    assert_response :gone
    assert_nil response.location
    assert_not_includes response.headers["Set-Cookie"].to_s, "auth_sid="
  end

  private

  def navigation_headers
    { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
  end
end
