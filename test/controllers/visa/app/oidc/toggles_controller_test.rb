# frozen_string_literal: true

require "test_helper"

class Visa::App::Oidc::TogglesControllerTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  test "refuses speculative navigation and duplicate handoff parameters" do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    BaseAuthAdmissionCoordinator.stub(
      :read_switch_handoff!, ->(**) {
                               flunk("invalid input reached handoff validation")
                             },
    ) do
      get "/oidc/toggle?toggle_handoff=first&toggle_handoff=second", headers: navigation

      assert_response :bad_request
      assert_nil response.location
      get "/oidc/toggle?toggle_handoff=first", headers: navigation.merge("Sec-Purpose" => "prefetch")

      assert_response :bad_request
      assert_nil response.location
      assert_includes response.headers.fetch("Cache-Control"), "no-store"
      assert_equal "no-referrer", response.headers.fetch("Referrer-Policy")
      get "/oidc/toggle?toggle_handoff=first"

      assert_response :bad_request
      head "/oidc/toggle?toggle_handoff=first", headers: navigation

      assert_response :bad_request
    end

    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path("https://#{host}/oidc/switch")
    end
  end
end
