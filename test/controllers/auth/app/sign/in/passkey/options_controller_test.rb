# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::Passkey::OptionsControllerTest < ActionController::TestCase
  self.fixture_table_names = []

  # Stands in for an unreachable Valkey: RedisCacheStore swallows the error and answers nil.
  class UnreachableCounter
    def increment(*, **) = nil
  end

  test "returns an inline error without issuing a challenge for a blank identifier" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    admission = Object.new
    input = {
      identifier_type: "telephone",
      telephone: "  ",
      email: "person@example.test",
      identifier: "legacy@example.test",
    }

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:issue_challenge!, ->(*) { flunk("must not issue a challenge") }) do
            post :create, params: input, format: :json
          end
        end
      end
    end

    assert_response :unprocessable_content
    assert_equal "text/plain", response.media_type
    assert_equal I18n.t("sign.app.authentication.passkey.new.identifier_required"), response.body
  end

  test "rejects non-string identifier payloads as unprocessable plain text" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    admission = Object.new

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:issue_challenge!, ->(*) { flunk("must not issue a challenge") }) do
            [
              { identifier_type: "email", email: ["person@example.test"] },
              { identifier_type: "email", email: { nested: "person@example.test" } },
            ].each do |fields|
              post :create, params: fields, format: :json

              assert_response :unprocessable_content
              assert_equal "text/plain", response.media_type
              assert_equal I18n.t("sign.app.authentication.passkey.new.identifier_required"), response.body
            end
          end
        end
      end
    end
  end

  test "rejects missing and unsupported identifier types without falling back to email" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    admission = Object.new
    input = {
      email: "person@example.test",
      identifier: "legacy@example.test",
    }

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:issue_challenge!, ->(*) { flunk("must not issue a challenge") }) do
            [input, input.merge(identifier_type: "other")].each do |fields|
              post :create, params: fields, format: :json

              assert_response :unprocessable_content
            end
          end
        end
      end
    end
  end

  test "issues indistinguishable options for resolved and unresolved identifiers" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    admission = Object.new
    subject = "a" * 21
    resolver = Minitest::Mock.new
    resolver.expect(
      :call, PasskeySignInIdentityResolverQuery::Identity.new(subject_ref: subject), [],
      identifier: "person@example.test", identifier_type: :email,
    )
    resolver.expect(:call, nil, [], identifier: "unknown", identifier_type: :telephone)
    resolver.expect(
      :call, PasskeySignInIdentityResolverQuery::Identity.new(subject_ref: subject), [],
      identifier: "09012345678", identifier_type: :telephone,
    )
    targets = []
    issue =
      lambda do |_binding, selected_identity_key: nil|
        targets << selected_identity_key
        ["challenge-id", { allowCredentials: [] }]
      end

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:issue_challenge!, issue) do
            # Turnstile placement is covered by its own tests; this one varies only the identifier.
            @controller.stub(:passkey_turnstile_verified?, true) do
              PasskeySignInIdentityResolverQuery.stub(:new, -> { resolver }) do
                post :create, params: { identifier_type: "email", email: "person@example.test" }, format: :json

                assert_response :ok
                resolved = response.parsed_body
                post :create, params: { identifier_type: "telephone", telephone: "unknown" }, format: :json

                assert_response :ok
                assert_equal resolved, response.parsed_body
                assert_empty resolved.fetch("options").fetch("allowCredentials")
                post :create, params: { identifier_type: "telephone", telephone: "09012345678" }, format: :json

                assert_response :ok
                assert_equal resolved, response.parsed_body
              end
            end
          end
        end
      end
    end

    assert_equal ["app:#{subject}", "app:0", "app:#{subject}"], targets
    resolver.verify
  end

  test "org realm skips app identifier validation and app identity resolution" do
    @controller = Auth::Org::Sign::In::Passkey::OptionsController.new
    @request.host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    @request.env["HTTPS"] = "on"
    admission = Object.new
    captured_keys = []
    issue =
      lambda do |_binding, selected_identity_key: nil|
        captured_keys << selected_identity_key
        ["org-challenge-id", { allowCredentials: [] }]
      end

    @controller.stub(:current_fapi_admission, admission) do
      @controller.stub(:usable_passkey_admission?, true) do
        @controller.stub(:issue_challenge!, issue) do
          PasskeySignInIdentityResolverQuery.stub(:new, -> { flunk("must not resolve app identity for org") }) do
            post :create, format: :json
          end
        end
      end
    end

    assert_response :ok
    assert_equal [nil], captured_keys
  end

  test "an unreachable rate-limit counter refuses challenge issuance with 503" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    admission = Object.new

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(:issue_challenge!, ->(*) { flunk("must not issue a challenge") }) do
            Rails.configuration.x.rate_limit.fetch(:store).with(UnreachableCounter.new) do
              post :create, params: { identifier_type: "email", email: "person@example.test" }, format: :json
            end
          end
        end
      end
    end

    assert_response :service_unavailable
  end

  test "challenge issuance requires a stealth Turnstile token bound to the admitted ceremony" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    Flipper.enable(:sign_in_available_app)
    transaction_id = PublicId.generate
    admission = Struct.new(:admitted_auth_ceremony_session_id, :authorization_transaction).new(
      42, Struct.new(:transaction_id).new(transaction_id),
    )
    identifier = { identifier_type: "email", email: "person@example.test" }
    verifier_calls = []
    issued = []

    @controller.stub(:current_passkey_page?, true) do
      @controller.stub(:current_fapi_admission, admission) do
        @controller.stub(:usable_passkey_admission?, true) do
          @controller.stub(
            :issue_challenge!, ->(*) {
                                 issued << true and ["challenge-id", { allowCredentials: [] }]
                               },
          ) do
            PasskeySignInIdentityResolverQuery.stub(:new, -> { ->(**) { } }) do
              # Missing and blank tokens never reach the verifier.
              [identifier, identifier.merge("cf-turnstile-response" => "")].each do |fields|
                Turnstile::VerifierFactory.current.stub(:verify_for_ceremony, ->(**) { flunk("must not verify") }) do
                  post :create, params: fields, format: :json
                end

                assert_response :unprocessable_content
                assert_equal I18n.t("sign.app.authentication.passkey.new.turnstile_failed"), response.body
              end

              # A rejected token (failed, replayed or bound to another ceremony) issues no challenge.
              Turnstile::VerifierFactory.current.stub(:verify_for_ceremony, { "success" => false }) do
                post :create, params: identifier.merge("cf-turnstile-response" => "rejected-token"), format: :json
              end

              assert_response :unprocessable_content
              assert_empty issued

              verify =
                lambda do |**arguments|
                  verifier_calls << arguments
                  { "success" => true }
                end
              Turnstile::VerifierFactory.current.stub(:verify_for_ceremony, verify) do
                post :create, params: identifier.merge("cf-turnstile-response" => "fresh-token"), format: :json
              end

              assert_response :ok
              assert_equal [true], issued
            end
          end
        end
      end
    end

    arguments = verifier_calls.sole

    assert_equal "fresh-token", arguments.fetch(:token)
    assert_equal :stealth, arguments.fetch(:mode)
    assert_equal "42", arguments.fetch(:ceremony_id)
    assert_equal "signin_passkey", arguments.fetch(:expected_action)
    assert_equal @request.host, arguments.fetch(:expected_hostname)
    assert_equal Digest::SHA256.hexdigest(transaction_id), arguments.fetch(:expected_cdata)
  end
end
