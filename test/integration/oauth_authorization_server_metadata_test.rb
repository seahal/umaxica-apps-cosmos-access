# frozen_string_literal: true

require "test_helper"

class OauthAuthorizationServerMetadataTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  %w(client operator).each do |realm|
    test "OAuth metadata describes the #{realm} issuer without OIDC-only members" do
      issuer = URI(OidcIssuer.for_resource_type(realm))
      host! issuer.host
      https!
      get "/.well-known/oauth-authorization-server"

      assert_response :ok
      assert_equal "application/json", response.media_type
      assert_nil response.headers["Set-Cookie"]
      metadata = response.parsed_body

      assert_equal issuer.to_s, metadata.fetch("issuer")
      assert metadata.fetch("require_pushed_authorization_requests")
      assert_equal ["query"], metadata.fetch("response_modes_supported")
      assert_equal ["private_key_jwt"], metadata.fetch("token_endpoint_auth_methods_supported")
      assert_equal OidcIssuer.introspection_endpoint(realm), metadata.fetch("introspection_endpoint")
      oidc_only_members = %w(
        userinfo_endpoint end_session_endpoint backchannel_logout_supported
        backchannel_logout_session_supported subject_types_supported
        id_token_signing_alg_values_supported prompt_values_supported claims_supported
      )

      assert_empty metadata.keys & oidc_only_members

      get "/.well-known/openid-configuration"

      assert_response :ok
      assert_nil response.headers["Set-Cookie"]
      assert_equal response.parsed_body.except(*oidc_only_members), metadata
    end
  end
end
