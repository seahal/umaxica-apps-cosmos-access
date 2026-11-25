# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::Passkey::VerificationsControllerTest < ActionController::TestCase
  test "refuses a verified owner that differs from the challenge identity" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    challenge = Webauthn::ChallengeStore::SelectedAuthentication.new(
      challenge: "raw-challenge", selected_identity_key: "app:#{"a" * 21}",
    )
    result = ClientAuthPasskeyAuthenticator::Result.new(
      status: :success, subject_ref: "b" * 21, authentication_event_at: Time.current,
      authentication_epoch: 1, reason: nil,
    )
    authenticator = Object.new
    authenticator.define_singleton_method(:call) { |**| result }
    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { authenticator }) do
      @controller.stub(:current_passkey_page?, true) do
        @controller.stub(:current_fapi_admission, Object.new) do
          @controller.stub(:usable_passkey_admission?, true) do
            @controller.stub(:consume_authentication_challenge!, challenge) do
              @controller.stub(:current_auth_session!, -> { flunk("must not record authentication") }) do
                post :create, params: { assertion_json: "{}" }
              end
            end
          end
        end
      end
    end

    assert_response :bad_request
  end

  test "refuses a dummy challenge without checking the credential" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    challenge = Webauthn::ChallengeStore::SelectedAuthentication.new(
      challenge: "raw-challenge", selected_identity_key: "app:0",
    )
    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { flunk("must not check a credential for a dummy challenge") }) do
      @controller.stub(:current_passkey_page?, true) do
        @controller.stub(:current_fapi_admission, Object.new) do
          @controller.stub(:usable_passkey_admission?, true) do
            @controller.stub(:consume_authentication_challenge!, challenge) do
              @controller.stub(:current_auth_session!, -> { flunk("must not record authentication") }) do
                post :create, params: { assertion_json: "{}" }
              end
            end
          end
        end
      end
    end

    assert_response :bad_request
    assert_equal I18n.t("sign.app.authentication.operation_unavailable"), response.body
  end

  test "records authentication for the verified owner fixed by the challenge" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    subject = "a" * 21
    challenge = Webauthn::ChallengeStore::SelectedAuthentication.new(
      challenge: "raw-challenge", selected_identity_key: "app:#{subject}",
    )
    result = ClientAuthPasskeyAuthenticator::Result.new(
      status: :success, subject_ref: subject, authentication_event_at: Time.current,
      authentication_epoch: 1, reason: nil,
    )
    authenticator = Minitest::Mock.new
    authenticator.expect(
      :call, result, [], credential_params: {}, challenge: "raw-challenge",
                         expected_subject: subject,
    )
    ceremony = Minitest::Mock.new
    ceremony.expect(
      :record_authentication_evidence!, nil, [], method: "passkey", subject_ref: subject,
                                                 authentication_epoch: 1,
    )

    ClientAuthPasskeyAuthenticator.stub(:new, ->(**) { authenticator }) do
      @controller.stub(:current_passkey_page?, true) do
        @controller.stub(:current_fapi_admission, Object.new) do
          @controller.stub(:usable_passkey_admission?, true) do
            @controller.stub(:consume_authentication_challenge!, challenge) do
              @controller.stub(:current_auth_session!, nil) do
                with_admission = ->(_admission, &block) { block.call(nil, nil, ceremony, nil) }
                @controller.stub(:with_live_authentication_admission!, with_admission) do
                  post :create, params: { assertion_json: "{}" }
                end
              end
            end
          end
        end
      end
    end

    assert_redirected_to auth_app_sign_oidc_handoff_path
    assert_response :see_other
    authenticator.verify
    ceremony.verify
  end
end
