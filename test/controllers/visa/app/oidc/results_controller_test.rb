# frozen_string_literal: true

require "test_helper"

class Visa::App::Oidc::ResultsControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
  end

  test "rejects speculative result navigation before consuming a reference" do
    BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, ->(**) { flunk("result was consumed") }) do
      get visa_app_oidc_result_path,
          params: { result_ref: SecureRandom.uuid, transaction_ref: "A" * 21 },
          headers: navigation_headers.merge("Sec-Purpose" => "prefetch, prerender")
    end

    assert_response :bad_request
    assert_equal "private, no-store", response.headers.fetch("Cache-Control")
    assert_equal "no-referrer", response.headers.fetch("Referrer-Policy")
    assert_not_includes response.body, "result_ref"
  end

  test "rejects a result reference with duplicate security parameters before consumption" do
    reference = SecureRandom.uuid
    path = "#{visa_app_oidc_result_path}?result_ref=#{reference}&result_ref=#{SecureRandom.uuid}" \
           "&transaction_ref=#{"A" * 21}"

    BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, ->(**) { flunk("result was consumed") }) do
      get path, headers: navigation_headers
    end

    assert_response :bad_request
    assert_not_includes response.body, reference
  end

  test "requires top-level document navigation" do
    BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, ->(**) { flunk("result was consumed") }) do
      get visa_app_oidc_result_path,
          params: { result_ref: SecureRandom.uuid, transaction_ref: "A" * 21 }
    end

    assert_response :bad_request
  end

  test "a cross-site return with a hidden root offers one same-origin continuation" do
    transaction_ref = "A" * 21
    query = { result_ref: SecureRandom.uuid, transaction_ref: }
    transaction = ClientOidcAuthorizationTransaction.new(
      client_id: "base-app-ww", response_type: "code", scope: "openid",
      redirect_uri: OidcClientRegistry.find!("base-app-ww").redirect_uris_by_realm.fetch("client").first,
      login_challenge_expires_at: 5.minutes.from_now, expires_at: 5.minutes.from_now,
    )
    transaction.par_context = ClientOidcParContext.new(issuer: OidcIssuer.for_resource_type("client"), realm: "app")
    relation = ClientOidcAuthorizationTransaction.all
    denied =
      lambda do |**|
        raise BaseAuthAdmissionCoordinator::Denied.new(
          code: "return_binding_mismatch", context: { reason: "root_session_missing" },
        )
      end

    transaction.stub(:authenticated?, true) do
      relation.stub(:find_by, transaction) do
        ClientOidcAuthorizationTransaction.stub(:includes, relation) do
          BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, denied) do
            BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, ->(**) { flunk("result was consumed") }) do
              get visa_app_oidc_result_path, params: query,
                                             headers: navigation_headers.merge("Sec-Fetch-Site" => "cross-site")

              assert_response :ok
              assert_equal "private, no-store", response.headers["Cache-Control"]
              assert_equal "no-referrer", response.headers["Referrer-Policy"]
              assert_select "main a[href=?]", visa_app_oidc_result_path(**query)

              get visa_app_oidc_result_path, params: query,
                                             headers: navigation_headers.merge("Sec-Fetch-Site" => "same-origin")

              assert_response :bad_request
            end
          end
        end
      end
    end
  end

  [
    [ClientToken, ClientDeviceSession, ClientOidcAuthorizationTransaction, ClientOidcParContext,
     "client", "app", "base-app-ww", "PUBLIC_VISA_SERVICE_URL", :visa_app_oidc_result_path,],
    [OperatorToken, OperatorDeviceSession, OperatorOidcAuthorizationTransaction, OperatorOidcParContext,
     "operator", "org", "base-org-ww", "PUBLIC_VISA_STAFF_URL", :visa_org_oidc_result_path,],
  ].each do |token_class, device_class, transaction_class, par_class, type, realm, client_id, host_key, result_route|
    test "Visa #{realm} sign-in completion offers registration only for an unbound root" do
      host = ENV.fetch(host_key)
      host!(host)
      client = OidcClientRegistry.find!(client_id)
      callback = client.redirect_uris_by_realm.fetch(type).first
      transaction = transaction_class.new(
        transaction_id: "a" * 21, client_id: client.client_id, response_type: "code",
        redirect_uri: callback, scope: "openid", state: "state", intent: "sign_in",
        login_challenge_expires_at: 5.minutes.from_now, expires_at: 5.minutes.from_now,
      )
      transaction.par_context = par_class.new(issuer: OidcIssuer.for_resource_type(type), realm: realm)
      device = device_class.create!(subject_public_id: "dbsc-result-subject")
      root = token_class.create!(
        subject_public_id: device.subject_public_id, device_session: device,
        authentication_epoch: 0,
      )
      root.update!(authentication_context: "normal") if type == "operator"
      refresh_token = root.rotate_refresh_token!
      finalized = VisaAppOidcAuthorizationResultFinalizer::Result.new(
        root_token: root, access_token: "test-access", access_expires_at: 1.minute.from_now,
        refresh_token: refresh_token, authorization_code: "test-code", code_expires_at: 1.minute.from_now,
      )

      previous_challenge = root.dbsc_challenges.create!(
        purpose: "registration", challenge: SecureRandom.hex(16), expires_at: 1.minute.from_now,
      ).challenge

      with_finalized_result(transaction, transaction_class, finalized, realm) do
        get(
          public_send(result_route),
          params: { result_ref: SecureRandom.uuid, transaction_ref: transaction.transaction_id },
          headers: navigation_headers,
        )
      end

      assert_response :see_other
      assert_equal URI(callback).host, URI(response.location).host
      challenge = root.dbsc_challenges.find_by!(purpose: "registration")

      assert_not_equal previous_challenge, challenge.challenge
      registration = response.headers.fetch("Secure-Session-Registration")
      value = registration[/challenge="([^"]+)"/, 1]

      assert_equal challenge.challenge, OpenSSL::Digest::SHA256.hexdigest(value)
      assert_equal DbscHeaderSerializer.registration(path: "/dbsc/session", challenge: value), registration
      assert response.cookies.key?(AuthenticationCookieName.refresh)
      assert_not root.reload.binding_method_dbsc?

      root.update!(
        DbscRecordAdapter.binding_method_attribute(root) => DbscRecordAdapter.binding_method_class(root)::DBSC,
        DbscRecordAdapter.dbsc_status_attribute(root) => DbscRecordAdapter.dbsc_status_class(root)::ACTIVE,
        :dbsc_session_id => SecureRandom.uuid,
      )

      blank_state_transaction = transaction_class.new(
        transaction_id: "b" * 21, client_id: client.client_id, response_type: "code",
        redirect_uri: callback, scope: "openid", state: "", intent: "sign_in",
        login_challenge_expires_at: 5.minutes.from_now, expires_at: 5.minutes.from_now,
      )
      blank_state_transaction.par_context = par_class.new(issuer: OidcIssuer.for_resource_type(type), realm: realm)
      with_finalized_result(blank_state_transaction, transaction_class, finalized, realm) do
        get(
          public_send(result_route),
          params: { result_ref: SecureRandom.uuid, transaction_ref: blank_state_transaction.transaction_id },
          headers: navigation_headers,
        )
      end

      assert_response :see_other
      callback_params = URI.decode_www_form(URI.parse(response.location).query).to_h

      assert_equal "test-code", callback_params.fetch("code")
      assert_not callback_params.key?("state")
      assert_equal OidcIssuer.for_resource_type(type), callback_params.fetch("iss")

      with_finalized_result(transaction, transaction_class, finalized.with(root_token: root), realm) do
        get(
          public_send(result_route),
          params: { result_ref: SecureRandom.uuid, transaction_ref: transaction.transaction_id },
          headers: navigation_headers,
        )
      end

      assert_response :see_other
      assert_nil response.headers["Secure-Session-Registration"]
      assert_equal challenge.challenge, challenge.reload.challenge
    end
  end

  private

  def with_finalized_result(transaction, transaction_class, finalized, realm)
    relation = Minitest::Mock.new
    relation.expect(:find_by, transaction, [], transaction_id: transaction.transaction_id, surface: realm)
    transaction.stub(:authenticated?, true) do
      transaction_class.stub(:includes, relation) do
        BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Object.new) do
          BaseAuthAdmissionCoordinator.stub(:consume_result_reference!, Object.new) do
            VisaAppOidcAuthorizationResultFinalizer.stub(:call!, finalized) { yield }
          end
        end
      end
    end
    relation.verify
  end

  def navigation_headers
    { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
  end
end
