# frozen_string_literal: true

require "test_helper"

class Auth::App::Social::LinkHandoffsControllerTest < ActionController::TestCase
  test "refuses a copied handoff without the initiating Access browser" do
    @request.host = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.host
    @request.env["HTTPS"] = "on"

    get :show, params: { link_handoff: "copied-envelope" }

    assert_response :bad_request
    assert_equal "private, no-store", response.headers.fetch("Cache-Control")
    assert_equal "no-referrer", response.headers.fetch("Referrer-Policy")
    assert_not_includes response.body, "copied-envelope"
  end
end
