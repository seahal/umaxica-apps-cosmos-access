# frozen_string_literal: true

require "test_helper"

class OidcConformanceSuiteClientsTest < ActiveSupport::TestCase
  SUITE_BASE = "https://www.certification.openid.net/test/a"

  setup do
    @previous_alias = ENV["OIDC_CONFORMANCE_SUITE_ALIAS"]
  end

  teardown do
    if @previous_alias.nil?
      ENV.delete("OIDC_CONFORMANCE_SUITE_ALIAS")
    else
      ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = @previous_alias
    end
  end

  test "no conformance client is registered while the suite alias is unset" do
    ENV.delete("OIDC_CONFORMANCE_SUITE_ALIAS")

    assert_nil OidcClientRegistry.find("oidf-conformance-1")
    assert_nil OidcClientRegistry.find("oidf-conformance-2")
  end

  test "a valid suite alias registers both clients with exact suite callback URIs and FAPI settings" do
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "umaxica-visa-app"

    {
      "oidf-conformance-1" => "#{SUITE_BASE}/umaxica-visa-app/callback",
      "oidf-conformance-2" => "#{SUITE_BASE}/umaxica-visa-app/callback?dummy1=lorem&dummy2=ipsum",
    }.each do |client_id, callback|
      client = OidcClientRegistry.find!(client_id)

      assert_equal [callback], client.redirect_uris
      assert OidcClientRegistry.valid_redirect_uri?(client_id, callback, resource_type: "client")
      assert_equal ["#{SUITE_BASE}/umaxica-visa-app/post_logout_redirect"], client.post_logout_redirect_uris
      assert_equal "client", client.resource_type
      assert_equal "private_key_jwt", client.registered_token_endpoint_auth_method
      assert_equal "PS256", client.id_token_signed_response_alg
      assert OidcClientRegistry.par_client?(client, resource_type: "client")
      assert_not OidcClientRegistry.valid_redirect_uri?(client_id, "#{SUITE_BASE}/other-alias/callback")
    end
  end

  test "each conformance client accepts only its own callback query" do
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "umaxica-visa-app"
    plain = "#{SUITE_BASE}/umaxica-visa-app/callback"

    assert_not OidcClientRegistry.valid_redirect_uri?(
      "oidf-conformance-1", "#{plain}?dummy1=lorem&dummy2=ipsum",
      resource_type: "client",
    )
    [plain, "#{plain}?dummy1=lorem", "#{plain}?dummy2=ipsum&dummy1=lorem"].each do |other|
      assert_not OidcClientRegistry.valid_redirect_uri?("oidf-conformance-2", other, resource_type: "client"), other
    end
  end

  test "suite alias length is accepted at 64 characters and rejected at 65" do
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "a" * 64

    assert OidcClientRegistry.find("oidf-conformance-1")

    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "a" * 65

    assert_raises(ArgumentError) { OidcClientRegistry.find("oidf-conformance-1") }
  end

  test "an empty or path-bearing suite alias stops client registration" do
    ["", "alias/../other", "-leading-dash"].each do |invalid_alias|
      ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = invalid_alias

      assert_raises(ArgumentError) { OidcClientRegistry.find("oidf-conformance-1") }
    end
  end

  test "setting the suite alias in production stops client registration" do
    ENV["OIDC_CONFORMANCE_SUITE_ALIAS"] = "umaxica-visa-app"

    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new("production")) do
      assert_raises(ArgumentError) { OidcClientRegistry.find("oidf-conformance-1") }
    end
  end
end
