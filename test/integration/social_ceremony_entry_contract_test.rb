# frozen_string_literal: true

require "test_helper"

class SocialCeremonyEntryContractTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  %w(google apple).each do |provider|
    test "#{provider} session and registration entry fail closed without redirect or state" do
      host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
      https!
      flag = :"social_ceremony_app_#{provider}"
      flags = [flag, :sign_in_available_app, :sign_up_available_app]
      previous = flags.index_with { |name| Flipper.enabled?(name) }
      flags.each { |name| Flipper.enable(name) }
      before = [ClientSignUpFlow.count, ClientSignInFlow.count, ClientToken.count, ClientAuthCeremonySession.count]
      {
        "/social/#{provider}/session" => :gone,
        "/social/#{provider}/registration" => :bad_request,
        "/social/#{provider}" => :service_unavailable,
      }.each do |path, expected|
        post(path)

        assert_response expected
        assert_includes response.headers.fetch("Cache-Control"), "no-store"
        assert_equal "この操作はできません", response.body if expected == :gone

        assert_nil response.location
        assert_equal before, [ClientSignUpFlow.count, ClientSignInFlow.count, ClientToken.count,
                              ClientAuthCeremonySession.count,]
      end
    ensure
      previous.each { |name, value| value ? Flipper.enable(name) : Flipper.disable(name) }
    end

    test "#{provider} cross-site submission remains blocked by CSRF protection" do
      original = Auth::App::UnavailableCeremoniesController.allow_forgery_protection
      Auth::App::UnavailableCeremoniesController.allow_forgery_protection = true
      host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
      https!
      post(
        "/social/#{provider}", params: { authenticity_token: "not-a-real-token" }, headers: {
          "Origin" => "https://attacker.example.test", "Sec-Fetch-Site" => "cross-site",
        },
      )

      assert_response :unprocessable_content
      assert_not_equal "Service unavailable", response.body
      assert_nil response.location
    ensure
      Auth::App::UnavailableCeremoniesController.allow_forgery_protection = original
    end

    test "#{provider} cannot start a ceremony through a GET" do
      host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
      https!
      ["/social/#{provider}/session", "/social/#{provider}/session/new",
       "/social/#{provider}/registration", "/social/#{provider}/registration/new",].each do |path|
        get path

        assert_response :not_found
        assert_nil response.location
      end
    end
  end
end
