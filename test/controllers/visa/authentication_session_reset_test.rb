# frozen_string_literal: true

require "test_helper"

class VisaAuthenticationSessionResetTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  setup do
    https!
  end

  [
    [ClientToken, ClientDeviceSession, ClientOidcAuthorizationTransaction, ClientOidcParContext,
     "client", "app", "base-app-ww", "PUBLIC_VISA_SERVICE_URL", :visa_app_oidc_result_path,],
    [OperatorToken, OperatorDeviceSession, OperatorOidcAuthorizationTransaction, OperatorOidcParContext,
     "operator", "org", "base-org-ww", "PUBLIC_VISA_STAFF_URL", :visa_org_oidc_result_path,],
  ].each do |token_class, device_class, transaction_class, par_class, type, realm, client_id, host_key, result_route|
    test "Visa #{realm} root issuance clears the Rails session and sets the new root cookies" do
      host = ENV.fetch(host_key)
      host! host
      client = OidcClientRegistry.find!(client_id)
      callback = client.redirect_uris_by_realm.fetch(type).first
      transaction_ref = "a" * 21
      state = "session-reset-state-#{realm}"
      authorization = transaction_class.new(
        transaction_id: transaction_ref, client_id: client.client_id, response_type: "code",
        redirect_uri: callback, scope: "openid", state:, intent: "sign_in",
        login_challenge_expires_at: 5.minutes.from_now, expires_at: 5.minutes.from_now,
      )
      authorization.par_context = par_class.new(issuer: OidcIssuer.for_resource_type(type), realm: realm)
      device = device_class.create!(subject_public_id: "session-reset-#{realm}-subject")
      root = token_class.create!(
        subject_public_id: device.subject_public_id, device_session: device,
        authentication_epoch: 0,
      )
      root.update!(authentication_context: "normal") if type == "operator"
      finalized = Visa::App::OidcAuthorizationResultFinalizer::Result.new(
        root_token: root, access_token: "test-access", access_expires_at: 1.minute.from_now,
        refresh_token: root.rotate_refresh_token!, authorization_code: "test-code-#{realm}",
        code_expires_at: 1.minute.from_now,
      )
      result_ref = SecureRandom.uuid
      browser_nonce = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
      session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY] = browser_nonce
      session[:preexisting_visa_authentication_state] = "pre-sign-in"
      relation = Minitest::Mock.new
      relation.expect(:find_by, authorization, [], transaction_id: transaction_ref, surface: realm)
      browser_binding_check =
        lambda do |transaction:, base_browser_nonce:, **|
          assert_equal transaction_ref, transaction.transaction_id
          assert_equal browser_nonce, base_browser_nonce
          Object.new
        end

      authorization.stub(:authenticated?, true) do
        transaction_class.stub(:includes, relation) do
          BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, browser_binding_check) do
            BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, Object.new) do
              Visa::App::OidcAuthorizationResultFinalizer.stub(:call!, finalized) do
                get(
                  public_send(result_route),
                  params: { result_ref:, transaction_ref: },
                  headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" },
                )
              end
            end
          end
        end
      end
      relation.verify

      assert_response :see_other
      assert response.cookies.key?(AuthenticationCookieName.access)
      assert response.cookies.key?(AuthenticationCookieName.refresh)
      assert_nil session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY]
      assert_nil session[:preexisting_visa_authentication_state]
      callback_params = URI.decode_www_form(URI(response.location).query).to_h

      assert_equal ["test-code-#{realm}", state, OidcIssuer.for_resource_type(type)],
                   callback_params.values_at("code", "state", "iss")
    end
  end

  test "App pending resolution preserves the browser nonce and existing session state" do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    client = OidcClientRegistry.find!("base-app-ww")
    transaction_ref = "b" * 21
    transaction = ClientOidcAuthorizationTransaction.new(
      transaction_id: transaction_ref, client_id: client.client_id, response_type: "code",
      redirect_uri: client.redirect_uris_by_realm.fetch("client").first, scope: "openid", state: "pending-state",
      intent: "sign_in", login_challenge_expires_at: 5.minutes.from_now, expires_at: 5.minutes.from_now,
    )
    transaction.par_context = ClientOidcParContext.new(issuer: OidcIssuer.for_resource_type("client"), realm: "app")
    pending = Visa::App::OidcAuthorizationResultFinalizer::PendingResolution.new(sessions: [], selections_required: 1)
    result_ref = SecureRandom.uuid
    browser_nonce = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY] = browser_nonce
    session[:preexisting_visa_authentication_state] = "pre-sign-in"
    relation = Minitest::Mock.new
    relation.expect(:find_by, transaction, [], transaction_id: transaction_ref, surface: "app")

    transaction.stub(:authenticated?, true) do
      ClientOidcAuthorizationTransaction.stub(:includes, relation) do
        BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Object.new) do
          BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, Object.new) do
            Visa::App::OidcAuthorizationResultFinalizer.stub(:call!, pending) do
              get visa_app_oidc_result_path,
                  params: { result_ref:, transaction_ref: },
                  headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
            end
          end
        end
      end
    end
    relation.verify

    assert_response :see_other
    assert_equal visa_app_sign_in_resolution_path(transaction_ref:), URI(response.location).path
    assert_equal browser_nonce, session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY]
    assert_equal "pre-sign-in", session[:preexisting_visa_authentication_state]
  end
end
