# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

class OidcTokenRevokerCoverageTest < ActiveSupport::TestCase
  self.fixture_table_names = %w(
    client_tokens client_device_sessions client_token_kinds client_token_statuses
    client_token_binding_methods client_token_dbsc_statuses
  )

  Token =
    Struct.new(:oidc_client_id, :oidc_jti) do
      def has_attribute?(name)
        %i(oidc_jti oidc_client_id).include?(name.to_sym)
      end

      def revoke!(status: "failed", now: Time.current)
        @revoke_arguments = { status: status, now: now }
        @revoked = true
      end

      attr_reader :revoke_arguments

      def revoked?
        @revoked == true
      end

      def parent_token
        self
      end

      def with_lock
        yield
      end
    end

  test "rejects invalid client authentication" do
    service = ::OidcTokenRevoker.new(
      token: "token",
      client_id: "client-1",
      client_secret: "secret",
      host: "app.example.test",
    )

    OidcClientRegistry.stub(:authenticate, false) do
      result = service.call

      assert_not result.success?
      assert_equal "invalid_client", result.error
    end
  end

  test "rejects an authenticated client from the wrong surface realm" do
    service = ::OidcTokenRevoker.new(
      token: "token",
      client_id: "client-1",
      client_secret: "secret",
      expected_resource_type: "operator",
      host: "com.example.test",
    )
    client = Struct.new(:resource_type).new("client")

    OidcClientRegistry.stub(:find, client) do
      OidcIssuer.stub(:resource_type_for_client, "client") do
        OidcClientRegistry.stub(:authenticate, true) do
          result = service.call

          assert_not result.success?
          assert_equal "invalid_client", result.error
        end
      end
    end
  end

  test "revokes refresh token when the digest matches" do
    root = ClientToken.find(ActiveRecord::FixtureSet.identify(:one))
    token = OpAppGrant.create!(
      authentication_epoch: 0, client_token_id: root.id,
      device_session_id: root.device_session_id, oidc_client_id: "core-app-jp",
      oidc_scope: "openid", last_used_at: Time.current,
      refresh_token_expires_at: root.discard_at,
    )
    refresh_token = token.issue_refresh_token!
    service = ::OidcTokenRevoker.new(
      token: refresh_token,
      client_id: "core-app-jp",
      client_secret: "secret",
      host: "app.example.test",
    )

    OidcClientRegistry.stub(:authenticate, true) do
      service.stub(:client_resource_type, "client") do
        result = service.call

        assert_predicate result, :success?
        assert_predicate token.reload, :revoked?
      end
    end
  end

  test "revokes access token when refresh token parsing fails" do
    root = ClientToken.create!(subject_public_id: PublicId.generate, authentication_epoch: 0)
    token = OpAppGrant.create!(
      authentication_epoch: 0, client_token_id: root.id,
      device_session_id: root.device_session_id, oidc_client_id: "core-app-jp",
      oidc_scope: "openid", oidc_jti: "jti-1", last_used_at: Time.current,
      refresh_token_expires_at: root.discard_at,
    )
    service = ::OidcTokenRevoker.new(
      token: "access-token",
      client_id: "core-app-jp",
      client_secret: "secret",
      host: "app.example.test",
    )

    client = Struct.new(:aud).new("aud-1")

    OidcClientRegistry.stub(:authenticate, true) do
      ClientToken.stub(:parse_refresh_token, nil) do
        OidcClientRegistry.stub(:find, client) do
          OidcClientRegistry.stub(:find!, client) do
            OidcIssuer.stub(:resource_type_for_client, "client") do
              OidcIssuer.stub(:for_client, "issuer") do
                OidcIssuer.stub(:jwt_issuer_id_for_client, "issuer-id") do
                  payload = {
                    "sid" => token.public_id,
                    "jti" => SecureRandom.uuid,
                    "client_id" => token.oidc_client_id,
                    "sub" => token.subject_public_id,
                    "exp" => 1.minute.from_now.to_i,
                  }
                  AuthenticationTokenService.stub(:decode, payload) do
                    service.stub(:find_rp_session_by_sid, token) do
                      result = service.call

                      assert_predicate result, :success?
                      assert_predicate token.reload, :revoked?
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  test "accepts an access-token revocation request when its client is no longer registered" do
    service = ::OidcTokenRevoker.new(
      token: "access-token",
      client_id: "removed-client",
      client_secret: "secret",
      host: "app.example.test",
    )

    OidcClientRegistry.stub(:authenticate, true) do
      ClientToken.stub(:parse_refresh_token, nil) do
        OidcClientRegistry.stub(:find, nil) do
          result = service.call

          assert_predicate result, :success?
          assert_nil result.error
        end
      end
    end
  end

  test "refresh token revocation ignores tokens for another client" do
    token = Token.new("other-client", nil)
    service = ::OidcTokenRevoker.new(
      token: "refresh.public.verifier",
      client_id: "client-1",
      client_secret: "secret",
      host: "app.example.test",
    )

    OidcClientRegistry.stub(:authenticate, true) do
      ClientToken.stub(:parse_refresh_token, ["public", "verifier"]) do
        service.stub(:client_resource_type, "client") do
          service.stub(:find_rp_session_by_public_id, token) do
            result = service.call

            assert_predicate result, :success?
            assert_not_predicate token, :revoked?
          end
        end
      end
    end
  end

  test "access token revocation refuses an unresolved sid" do
    service = ::OidcTokenRevoker.new(
      token: "access-token",
      client_id: "client-1",
      client_secret: "secret",
      host: "app.example.test",
    )

    client = Struct.new(:aud).new("aud-1")

    OidcClientRegistry.stub(:authenticate, true) do
      ClientToken.stub(:parse_refresh_token, nil) do
        OidcClientRegistry.stub(:find, client) do
          OidcClientRegistry.stub(:find!, client) do
            OidcIssuer.stub(:resource_type_for_client, "client") do
              OidcIssuer.stub(:for_client, "issuer") do
                OidcIssuer.stub(:jwt_issuer_id_for_client, "issuer-id") do
                  AuthenticationTokenService.stub(
                    :decode,
                    { "sid" => "sid-1", "jti" => SecureRandom.uuid },
                  ) do
                    service.stub(:find_rp_session_by_sid, nil) do
                      result = service.call

                      assert_predicate result, :success?
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
end
