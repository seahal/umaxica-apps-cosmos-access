# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::Passkey::OptionsControllerTest < ActionController::TestCase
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
end
