# typed: false
# frozen_string_literal: true

require "test_helper"

# Cancelling an Auth ceremony posts to Auth, which redirects through Visa to the relying party's
# registered callback. Browsers apply form-action to every hop, so each page carrying the cancel
# form must name the registered callback origins as well as Visa.
class AuthCancellationFormActionTest < ActionDispatch::IntegrationTest
  SUITE_ORIGIN = "https://www.certification.openid.net"

  PAGES = {
    "sign in" => "/sign/in",
    "sign up" => "/sign/up",
    "email sign-in" => "/sign/in/email/new",
    "secret sign-in" => "/sign/in/secret/new",
    "email sign-up" => "/sign/up/email/new",
    "email sign-up OTP" => "/sign/up/requirements/email/otp",
    "email sign-up birthdate" => "/sign/up/requirements/email/birthdate",
    "telephone sign-up" => "/sign/up/telephone/new",
    "telephone sign-up OTP" => "/sign/up/requirements/telephone/otp",
    "telephone sign-up passkey" => "/sign/up/requirements/telephone/passkey",
    "telephone sign-up birthdate" => "/sign/up/requirements/telephone/birthdate",
    "Google sign-up confirmation" => "/sign/up/requirements/google/confirmation",
    "Google sign-up birthdate" => "/sign/up/requirements/google/birthdate",
  }.freeze

  setup do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    @previous_alias = ENV["OIDC_CONFORMANCE_SUITE_ALIAS"]
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "umaxica-visa-app"
  end

  teardown do
    if @previous_alias.nil?
      ENV.delete("OIDC_CONFORMANCE_SUITE_ALIAS")
    else
      ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = @previous_alias
    end
  end

  PAGES.each do |label, path|
    test "#{label} names Visa and the registered App callback origins in form-action" do
      get path, headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      sources = form_action_sources

      assert_includes sources, OidcIssuer.for_resource_type("client").to_s.chomp("/")
      assert_includes sources, SUITE_ORIGIN
      assert_not_includes sources, "https://unregistered.example"
      assert(sources.none? { |source| source.include?("/test/a/") }, "form-action must name origins, not paths")
    end
  end

  test "an unset suite alias leaves the suite origin out of form-action" do
    ENV.delete("OIDC_CONFORMANCE_SUITE_ALIAS")

    get "/sign/in", headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

    assert_not_includes form_action_sources, SUITE_ORIGIN
  end

  private

  def form_action_sources
    directive =
      response.headers.fetch("Content-Security-Policy").split(";").map(&:strip)
        .find { |entry| entry.start_with?("form-action ") }
    directive.split(/\s+/).drop(1).map { |source| source.chomp("/") }
  end
end
