# frozen_string_literal: true

require "test_helper"

class BaseAppGoogleRegistrationStepsControllerTest < ActionDispatch::IntegrationTest
  test "existing Google registration URLs refuse requests without a bound candidate" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    headers = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    [auth_app_sign_up_requirements_google_confirmation_path,
     auth_app_sign_up_requirements_google_birthdate_path,].each do |path|
      get(path, headers:)

      assert_response :bad_request
      assert_equal "private, no-store", response.headers.fetch("Cache-Control")
      assert_nil response.location
      form_action = response.headers.fetch("Content-Security-Policy").split(";").map(&:strip)
        .find { |directive| directive.start_with?("form-action ") }.split(/\s+/).drop(1)
      # Visa /oidc/result ends the redirect chain after the birthdate submission.
      assert_includes form_action, OidcIssuer.for_resource_type("client").to_s.chomp("/")
    end
  end
end
