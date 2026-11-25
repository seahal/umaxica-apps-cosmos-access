# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

class RoutingEntrypointsTest < ActiveSupport::TestCase
  test "global routing entrypoints are loaded" do
    assert_nothing_raised { Rails.application.reload_routes! }

    assert_raises(ActionController::RoutingError) do
      Rails.application.routes.recognize_path(
        "http://auth.app.localhost/api/v0/preferences/theme",
        method: :get,
      )
    end

    root_route = Rails.application.routes.recognize_path("http://unregistered.invalid/")

    assert_equal "unknown_hosts", root_route[:controller]
    assert_equal "show", root_route[:action]
  end
end
