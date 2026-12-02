# frozen_string_literal: true

require "test_helper"
require "support/webauthn_fake_client_helper"

class VisaOauthPushedAuthorizationRequestsControllerTest < ActionDispatch::IntegrationTest
  include WebauthnFakeClientHelper

  self.fixture_table_names = []

  BASE_CLIENT_ID = "base-app-ww"

  setup do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
    @client = OidcClientRegistry.find!(BASE_CLIENT_ID)
    @endpoint = OidcIssuer.pushed_authorization_request_endpoint("client")
    @fields = {
      "client_id" => BASE_CLIENT_ID,
      "client_assertion_type" => OidcClientAssertionJwt::ASSERTION_TYPE,
      "response_type" => "code",
      "redirect_uri" => @client.redirect_uris_by_realm.fetch("client").first,
      "scope" => "openid",
      "state" => SecureRandom.urlsafe_base64(32, padding: false),
      "nonce" => SecureRandom.urlsafe_base64(32, padding: false),
      "code_challenge" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
      "code_challenge_method" => "S256",
      "dpop_jkt" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
    }
  end

  test "authenticated Base App PAR returns a short random handle and stores only its digest" do
    fields = @fields.merge(
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )

    post "/oauth/par", params: fields

    assert_response :created
    assert_includes response.headers.fetch("Cache-Control"), "no-store"
    assert_equal "no-cache", response.headers["Pragma"]
    assert_nil response.headers["Set-Cookie"]
    result = response.parsed_body
    request_uri = result.fetch("request_uri")
    reference = request_uri.delete_prefix(OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX)

    assert_match(/\A[A-Za-z0-9_-]{43}\z/, reference)
    assert_operator result.fetch("expires_in"), :>, 0
    assert_operator result.fetch("expires_in"), :<=, 60

    request_row = ClientOidcPushedRequest.find(Digest::SHA256.digest(reference))

    assert_equal OidcIssuer.for_resource_type("client"), request_row.issuer
    assert_equal "app", request_row.realm
    assert_equal BASE_CLIENT_ID, request_row.client_id
    assert_equal @fields.fetch("redirect_uri"), request_row.redirect_uri
    assert_equal "openid", request_row.scope
    assert_equal @fields.fetch("state"), request_row.state
    assert_equal @fields.fetch("nonce"), request_row.nonce
    assert_equal @fields.fetch("dpop_jkt"), request_row.dpop_jkt
    assert_equal @fields.fetch("code_challenge"), request_row.code_challenge
    assert_equal "S256", request_row.code_challenge_method
    assert_equal "omitted", request_row.prompt
    assert_equal(-1, request_row.max_age)
    assert_equal 60.seconds, request_row.expires_at - request_row.created_at
    assert_equal 1, ClientOidcPushedRequest.where(state: @fields.fetch("state")).count
  end

  {
    "client" => ["base-app-ww", "PUBLIC_VISA_SERVICE_URL", ClientOidcPushedRequest, ClientOidcStepUpRequest],
    "operator" => ["base-org-ww", "PUBLIC_VISA_STAFF_URL", OperatorOidcPushedRequest, OperatorOidcStepUpRequest],
  }.each do |resource_type, (client_id, host_key, pushed_requests, step_up_requests)|
    subject = (resource_type == "operator") ? "0123456789ABCDEF" : PublicId.generate

    test "#{client_id} PAR persists canonical step-up claims and requires an OP session" do
      host! ENV.fetch(host_key)
      client = OidcClientRegistry.find!(client_id)
      callback = URI.parse(client.redirect_uris_by_realm.fetch(resource_type).first)
      callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(client_id)
      claims = OidcAuthorizeRequestResolver::STEP_UP_CLAIMS
      fields = @fields.merge(
        "client_id" => client_id,
        "redirect_uri" => callback.to_s,
        "prompt" => "login",
        "step_up_subject" => subject,
        "claims" => claims,
        "client_assertion" => OidcClientAssertionJwt.issue(
          client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
        ),
      )

      post "/oauth/par", params: signed_step_up_par_fields(fields)

      assert_response :created
      request_uri = response.parsed_body.fetch("request_uri")
      digest = BasePushedAuthorizationConsumer.reference_digest!(request_uri)
      pending = pushed_requests.find(digest)
      step_up = step_up_requests.find(digest)

      assert_equal callback.to_s, pending.redirect_uri
      assert_equal OidcAuthorizeRequestResolver.step_up_claims_digest(
        OidcClientAssertionStepUpExpectationValue.new(grant: subject, subject:),
      ), step_up.claims_digest
      assert_equal OidcAuthorizeRequestResolver::STEP_UP_ACR, step_up.acr
      assert_equal pending.expires_at, step_up.expires_at

      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
      get "/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation

      assert_response :see_other
      get response.location, headers: navigation

      assert_response :see_other
      result = URI.parse(response.location)

      assert_equal callback.host, result.host
      assert_equal callback.path, result.path
      assert_equal ["login_required", pending.state, pending.issuer],
                   URI.decode_www_form(result.query).to_h.values_at("error", "state", "iss")
      assert_not pushed_requests.exists?(digest)
      assert_not step_up_requests.exists?(digest)
    end

    %i(subject grant).each do |mismatch|
      test "#{client_id} Visa refuses step-up for another #{mismatch} before Auth" do
        host! ENV.fetch(host_key)
        root = install_silent_browser_session(resource_type:)
        grant_model, key =
          (resource_type == "client") ? [OpAppGrant, :client_token_id] :
                 [OpOrgGrant, :operator_token_id]
        grant = grant_model.create!(
          key => root.id, :oidc_client_id => client_id, :authentication_epoch => root.authentication_epoch,
          :dpop_jkt => @fields.fetch("dpop_jkt"),
        )
        callback = URI.parse(OidcClientRegistry.find!(client_id).redirect_uris_by_realm.fetch(resource_type).first)
        callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(client_id)
        other_subject = (resource_type == "operator") ? "FEDCBA9876543210" : PublicId.generate
        expected_subject = (mismatch == :subject) ? other_subject : root.subject_public_id
        expected_grant = (mismatch == :grant) ? PublicId.generate : grant.public_id
        fields = @fields.merge(
          "client_id" => client_id, "redirect_uri" => callback.to_s, "step_up_subject" => expected_subject,
          "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS, "prompt" => "login",
          "client_assertion" => OidcClientAssertionJwt.issue(
            client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
          ),
        )
        post("/oauth/par", params: signed_step_up_par_fields(fields, grant: expected_grant))

        assert_response :created
        request_uri = response.parsed_body.fetch("request_uri")
        navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
        get("/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation)
        3.times do
          break if URI(response.location).host == callback.host

          follow_redirect!(headers: navigation)
        end

        assert_response :see_other
        result = URI(response.location)

        assert_equal callback.host, result.host
        assert_equal callback.path, result.path
        assert_equal "login_required", URI.decode_www_form(result.query).to_h.fetch("error")
      end
    end

    test "#{client_id} step-up PAR expires at the sixty-second boundary" do
      host! ENV.fetch(host_key)
      client = OidcClientRegistry.find!(client_id)
      callback = URI.parse(client.redirect_uris_by_realm.fetch(resource_type).first)
      callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(client_id)
      fields = @fields.merge(
        "client_id" => client_id, "step_up_subject" => subject, "redirect_uri" => callback.to_s,
        "prompt" => "login", "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS,
        "client_assertion" => OidcClientAssertionJwt.issue(
          client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
        ),
      )
      post "/oauth/par", params: signed_step_up_par_fields(fields)

      assert_response :created
      request_uri = response.parsed_body.fetch("request_uri")
      digest = BasePushedAuthorizationConsumer.reference_digest!(request_uri)
      pending = pushed_requests.find(digest)
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      assert_equal 60.seconds, pending.expires_at - pending.created_at
      pushed_requests.stub(:database_now, pending.expires_at) do
        get "/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation

        assert_response :bad_request
        assert_nil response.location
      end
      assert pushed_requests.exists?(digest)
      assert step_up_requests.exists?(digest)
    end

    test "#{client_id} PAR refuses inconsistent step-up callback and claims" do
      host! ENV.fetch(host_key)
      client = OidcClientRegistry.find!(client_id)
      sign_in_uri = client.redirect_uris_by_realm.fetch(resource_type).first
      callback = URI.parse(sign_in_uri)
      callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(client_id)
      claims = OidcAuthorizeRequestResolver::STEP_UP_CLAIMS
      extra_claims = JSON.parse(claims)
      extra_claims.fetch("id_token")["email"] = { "essential" => true }
      invalid_requests = [
        { "claims" => nil },
        { "step_up_subject" => nil },
        { "prompt" => nil },
        { "claims" => "{" },
        { "claims" => claims.sub(OidcAuthorizeRequestResolver::STEP_UP_ACR, "urn:example:other") },
        { "claims" => JSON.generate(extra_claims) },
        { "acr_values" => "urn:example:other" },
        { "toggle_ref" => "ignored" },
        { "redirect_uri" => sign_in_uri },
      ]
      invalid_requests.each do |overrides|
        fields = @fields.merge(
          "client_id" => client_id, "step_up_subject" => subject, "redirect_uri" => callback.to_s,
          "claims" => claims, "prompt" => "login",
          "client_assertion" => OidcClientAssertionJwt.issue(
            client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
          ),
        ).merge(overrides).compact
        assert_no_difference(-> { pushed_requests.count + step_up_requests.count }) do
          post "/oauth/par", params: signed_step_up_par_fields(fields)
        end

        assert_response :bad_request
        assert_equal "invalid_request", response.parsed_body.fetch("error")
      end
    end

    test "#{client_id} Visa refuses a PAR whose callback and stored purpose disagree" do
      host! ENV.fetch(host_key)
      client = OidcClientRegistry.find!(client_id)
      sign_in_uri = client.redirect_uris_by_realm.fetch(resource_type).first
      step_up_uri = URI.parse(sign_in_uri)
      step_up_uri.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(client_id)
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      [sign_in_uri, step_up_uri.to_s].each do |redirect_uri|
        fields = @fields.merge(
          "client_id" => client_id, "step_up_subject" => subject, "redirect_uri" => redirect_uri,
          "state" => SecureRandom.urlsafe_base64(32),
          "prompt" => "login", "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS,
          "client_assertion" => OidcClientAssertionJwt.issue(
            client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
          ),
        )
        fields = fields.except("claims", "step_up_subject") if redirect_uri == sign_in_uri
        post "/oauth/par", params: signed_step_up_par_fields(fields)

        assert_response :created
        request_uri = response.parsed_body.fetch("request_uri")
        digest = BasePushedAuthorizationConsumer.reference_digest!(request_uri)
        if redirect_uri == sign_in_uri
          step_up_requests.create!(
            reference_digest: digest, expires_at: pushed_requests.find(digest).expires_at,
            acr: OidcAuthorizeRequestResolver::STEP_UP_ACR,
            claims_digest: Digest::SHA256.digest(OidcAuthorizeRequestResolver::STEP_UP_CLAIMS),
          )
        else
          step_up_requests.find(digest).destroy!
        end

        get "/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation

        3.times do
          break unless response.redirect?

          location = URI(response.location)

          assert_includes %w(/oauth/authorize /oauth/authorize/bootstrap), location.path
          assert_equal request.host, location.host if location.host
          get response.location, headers: navigation
        end

        assert_response :bad_request
        assert_nil response.location
        assert pushed_requests.exists?(digest)
      end
    end
  end

  test "a registered non-Base client cannot supply step-up claims to PAR" do
    client_id = "core-app-jp"
    client = OidcClientRegistry.find!(client_id)
    fields = @fields.merge(
      "client_id" => client_id, "redirect_uri" => client.redirect_uris_by_realm.fetch("client").first,
      "prompt" => "login",
    )
    post "/oauth/par", params: fields.merge(
      "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: @endpoint),
    )

    assert_response :created

    assert_no_difference(["ClientOidcPushedRequest.count", "ClientOidcStepUpRequest.count"]) do
      post "/oauth/par", params: fields.merge(
        "state" => SecureRandom.urlsafe_base64(32),
        "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS,
        "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: @endpoint),
      )
    end

    assert_response :bad_request
    assert_equal "invalid_request", response.parsed_body.fetch("error")
  end

  test "App refresh promotes a successor without consuming other pending successors" do
    root = install_silent_browser_session
    proof_key = OpenSSL::PKey::RSA.generate(3072)
    proof_jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
    grant = create_app_step_up_grant(root, JitSecurityJwtThumbprintCalculator.calculate(proof_jwk))
    refresh = grant.issue_refresh_token!(expires_at: 10.minutes.from_now)
    first, second =
      grant.with_parent_and_self_lock do
        now = OpAppGrant.database_now
        [grant.stage_step_up_refresh_token!(now:).first, grant.stage_step_up_refresh_token!(now:).first]
      end

    assert_existing_app_refresh(refresh, proof_key, proof_jwk)
    assert_existing_app_refresh(second, proof_key, proof_jwk)
    assert_equal 1, grant.step_up_refresh_credentials.count
    post_app_refresh(refresh, proof_key, proof_jwk)

    assert_response :bad_request
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
    assert_existing_app_refresh(first, proof_key, proof_jwk)
    assert_equal 0, grant.step_up_refresh_credentials.count
  end

  test "a live App OP grant completes passkey step-up and redeems the code" do
    root = install_silent_browser_session
    verifier = SecureRandom.urlsafe_base64(32)
    proof_key = OpenSSL::PKey::RSA.generate(3072)
    proof_jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(proof_jwk)
    grant = create_app_step_up_grant(root, thumbprint)
    refresh = grant.issue_refresh_token!(expires_at: 10.minutes.from_now)
    callback = URI.parse(@fields.fetch("redirect_uri"))
    callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(BASE_CLIENT_ID)
    fields = @fields.merge(
      "step_up_subject" => root.subject_public_id,
      "redirect_uri" => callback.to_s, "prompt" => "login",
      "code_challenge" => Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
      "dpop_jkt" => thumbprint,
      "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS,
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    previous_authority = step_up_authority_snapshot(root, grant)
    post "/oauth/par", params: signed_step_up_par_fields(fields)

    assert_response :created
    request_uri = response.parsed_body.fetch("request_uri")
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    get "/oauth/authorize", params: { client_id: BASE_CLIENT_ID, request_uri: }, headers: navigation

    assert_response :see_other
    assert_equal "/oauth/authorize/bootstrap", URI(response.location).path
    api = step_up_account_api(root, available_methods: %w(passkey))
    after_handoff_expiry = nil
    ClientAuthApiClient.stub(:new, ->(realm:) { api }) do
      follow_redirect!(headers: navigation)

      assert_response :see_other
      assert_equal "/verification/handoff", URI(response.location).path
      entry_ref = URI.decode_www_form(URI(response.location).query).to_h.fetch("entry_ref")
      binding = ClientAuthAdmissionBinding.find_by!(entry_ref:)
      link = ClientOidcStepUpBinding.includes(:step_up_ceremony_transaction).find_by!(
        step_up_ceremony_transaction_id: binding.step_up_ceremony_transaction_id,
      )

      assert_equal grant.id, link.grant_id
      assert_equal "step_up_handoff", binding.purpose
      4.times do
        break if URI(response.location).path == "/verification"

        if URI(response.location).host == ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
          JitSessionCookieConfig.stub(:force_secure?, true) { follow_redirect!(headers: navigation) }
        else
          follow_redirect!(headers: navigation)
        end

        assert_response :redirect
      end
      assert_equal "/verification", URI(response.location).path

      assert_response :see_other
      after_handoff_expiry = assert_app_step_up_cookie_lifetime(binding, link.step_up_ceremony_transaction)
      JitSessionCookieConfig.stub(:force_secure?, true) { follow_redirect!(headers: navigation) }

      assert_response :ok
      assert_includes response.body, "/verification/passkey/options"
      assert_select ".registration-methods > li", count: 1
      assert_select "a.registration-method[href='/verification/totp']", count: 0
      assert_select "a.registration-method[href='/verification/email']", count: 0
    end
    api.verify
    code, root_access_cookie, visa_session =
      complete_step_up(root:, navigation:, realm: :app, options_at: after_handoff_expiry)

    assert_equal visa_session, session.to_hash
    assert_equal Digest::SHA256.hexdigest(root_access_cookie),
                 Digest::SHA256.hexdigest(cookies[AuthenticationCookieName.access].to_s)
    assert_nil session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY]
    transaction = ClientOidcAuthorizationTransaction.find_by!(state: fields.fetch("state"))
    exchange = exchange_passkey_code(code:, verifier:, proof_key:, proof_jwk:, thumbprint:, transaction:)
    replacement = exchange.fetch("refresh_token")

    assert_not_equal refresh, replacement
    assert_equal grant.public_id, ClientToken.parse_refresh_token(replacement).first
    assert_equal previous_authority, step_up_authority_snapshot(root, grant)
    assert_step_up_audit(ClientStepUpAuditOutbox, grant, transaction)
    assert_step_up_admission_refusal(fields, root, grant, "client", ClientStepUpAuditOutbox)
    assert_step_up_browser_cancellation(fields, root, grant, "client")
    assert_existing_app_refresh(refresh, proof_key, proof_jwk)
    assert_app_step_up_refused_in_advanced_mode(fields, root, grant)
    assert_app_step_up_refused_after_stop(fields:, root:, verifier:, key: proof_key, jwk: proof_jwk)
  end

  test "App Auth refuses TOTP when Advanced mode permits passkey only" do
    root = install_silent_browser_session
    grant = OpAppGrant.create!(
      client_token_id: root.id, oidc_client_id: BASE_CLIENT_ID, authentication_epoch: root.authentication_epoch,
      dpop_jkt: @fields.fetch("dpop_jkt"),
    )
    callback = URI.parse(@fields.fetch("redirect_uri"))
    callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(BASE_CLIENT_ID)
    fields = @fields.merge(
      "step_up_subject" => root.subject_public_id,
      "redirect_uri" => callback.to_s, "prompt" => "login", "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS,
    )
    transaction = prepare_app_step_up_transaction(fields, root, security_mode_id: SecurityModeConfigurable::ADVANCED)
    link = ClientOidcStepUpBinding.includes(:step_up_ceremony_transaction).find(transaction.id)
    ceremony = link.step_up_ceremony_transaction
    _, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: ceremony.transaction_id,
    )
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    get "/verification/totp", headers: { "HTTP_COOKIE" => "#{cookie_name}=#{sid}" }

    assert_response :see_other
    params = URI.decode_www_form(URI(response.location).query).to_h

    assert_equal ["unmet_authentication_requirements", transaction.state, OidcIssuer.for_resource_type("client")],
                 params.values_at("error", "state", "iss")
    assert_predicate ceremony.reload, :canceled?
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    audit = ClientStepUpAuditOutbox.find_by!(context_ref: ceremony.transaction_id, reason_code: "policy_refused")

    assert_equal Digest::SHA256.hexdigest(grant.public_id), audit.session_id_digest
  end

  test "a live Org OP grant completes passkey step-up and redeems the code" do
    host! ENV.fetch("PUBLIC_VISA_STAFF_URL")
    client_id = "base-org-ww"
    root = install_silent_browser_session(resource_type: "operator")
    verifier = SecureRandom.urlsafe_base64(32)
    proof_key = OpenSSL::PKey::RSA.generate(3072)
    proof_jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
    thumbprint = JitSecurityJwtThumbprintCalculator.calculate(proof_jwk)
    grant = OpOrgGrant.create!(
      operator_token_id: root.id, oidc_client_id: client_id, authentication_epoch: root.authentication_epoch,
      dpop_jkt: thumbprint,
    )
    callback =
      OidcClientRegistry.find!(client_id).redirect_uris.find do |uri|
        URI.parse(uri).path == AuthBoundaryAuthorityMap.step_up_callback_path_for(client_id)
      end
    fields = @fields.merge(
      "step_up_subject" => root.subject_public_id,
      "client_id" => client_id, "redirect_uri" => callback, "prompt" => "login",
      "dpop_jkt" => thumbprint,
      "code_challenge" => Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
      "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS,
      "client_assertion" => OidcClientAssertionJwt.issue(
        client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint("operator"),
      ),
    )
    previous_authority = step_up_authority_snapshot(root, grant)
    post "/oauth/par", params: signed_step_up_par_fields(fields)

    assert_response :created
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    get "/oauth/authorize", params: { client_id:, request_uri: response.parsed_body.fetch("request_uri") },
                            headers: navigation

    assert_response :see_other
    api = step_up_account_api(root)
    ClientAuthApiClient.stub(:new, ->(realm:) { api }) do
      follow_redirect!(headers: navigation)

      assert_response :see_other
      handoff = URI(response.location)

      assert_equal ENV.fetch("PUBLIC_AUTH_STAFF_URL"), handoff.host
      assert_equal "/verification/handoff", handoff.path
      entry_ref = URI.decode_www_form(handoff.query).to_h.fetch("entry_ref")
      binding = OperatorAuthAdmissionBinding.find_by!(entry_ref:)
      link = OperatorOidcStepUpBinding.find_by!(
        step_up_ceremony_transaction_id: binding.step_up_ceremony_transaction_id,
      )

      assert_equal grant.id, link.grant_id
      5.times do
        target = URI(response.location)
        follow_redirect!(headers: navigation)
        break if target.path == "/verification"

        assert_response :redirect
      end

      assert_response :ok
      assert_includes response.body, "/verification/passkey/options"
      assert_predicate binding.reload, :redeemed?
    end
    api.verify
    code, root_access_cookie, visa_session = complete_step_up(root:, navigation:, realm: :org)

    assert_equal visa_session, session.to_hash
    assert_equal Digest::SHA256.hexdigest(root_access_cookie),
                 Digest::SHA256.hexdigest(cookies[AuthenticationCookieName.access].to_s)
    assert_nil session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY]
    transaction = OperatorOidcAuthorizationTransaction.find_by!(state: fields.fetch("state"))
    exchange_passkey_code(code:, verifier:, proof_key:, proof_jwk:, thumbprint:, transaction:)

    assert_equal previous_authority, step_up_authority_snapshot(root, grant)
    assert_step_up_audit(OperatorStepUpAuditOutbox, grant, transaction)
    assert_step_up_admission_refusal(fields, root, grant, "operator", OperatorStepUpAuditOutbox)
    assert_step_up_browser_cancellation(fields, root, grant, "operator")
    assert_org_step_up_completion_policy_refusal(fields, root, grant)
    assert_org_auth_step_up_policy_refusal(fields, root, grant)
  end

  test "PAR rejects the retired toggle parameter" do
    post "/oauth/par", params: @fields.merge("toggle_ref" => SecureRandom.urlsafe_base64(32, false))

    assert_response :bad_request
    assert_equal "invalid_request", response.parsed_body.fetch("error")
  end

  test "Org echoes its cookie on the existing authorization path before consuming PAR" do
    host! ENV.fetch("PUBLIC_VISA_STAFF_URL")
    client = OidcClientRegistry.find!("base-org-ww")
    fields = @fields.merge(
      "client_id" => client.client_id,
      "redirect_uri" => client.redirect_uris_by_realm.fetch("operator").first,
      "client_assertion" => OidcClientAssertionJwt.issue(
        client_id: client.client_id, token_url: OidcIssuer.pushed_authorization_request_endpoint("operator"),
      ),
    )
    post "/oauth/par", params: fields

    assert_response :created
    request_uri = response.parsed_body.fetch("request_uri")
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    get "/oauth/authorize", params: { client_id: client.client_id, request_uri: }, headers: navigation

    assert_response :see_other
    continuation = URI(response.location)

    assert_equal "/oauth/authorize", continuation.path
    assert_equal ["ticket"], URI.decode_www_form(continuation.query).map(&:first)

    open_session do |other|
      other.get(continuation.to_s, headers: navigation)

      assert_equal 400, other.response.status
    end

    get continuation.to_s, headers: navigation.merge("Sec-Purpose" => "prefetch")

    assert_response :bad_request

    get continuation.to_s, headers: navigation

    assert_response :see_other
    assert_equal ENV.fetch("PUBLIC_AUTH_STAFF_URL"), URI(response.location).host

    get continuation.to_s, headers: navigation

    assert_response :bad_request
  end

  { "passkey" => "aal2", "google" => "aal1" }.each do |method, expected_acr|
    test "the browser returns an authenticated Base App ceremony to the registered callback for #{method}" do
      fields = @fields.merge(
        "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
      )
      verifier = SecureRandom.urlsafe_base64(32)
      proof_key = OpenSSL::PKey::RSA.generate(3072)
      proof_jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
      thumbprint = JitSecurityJwtThumbprintCalculator.calculate(proof_jwk)
      fields.merge!(
        "code_challenge" => Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
        "dpop_jkt" => thumbprint,
      )
      post "/oauth/par", params: fields

      assert_response :created
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
      get "/oauth/authorize", params: {
        client_id: BASE_CLIENT_ID, request_uri: response.parsed_body.fetch("request_uri"),
      }, headers: navigation

      assert_response :see_other
      assert_includes URI.parse(response.location).path, "bootstrap"
      assert_navigation_survives_speculation(response.location, navigation:)

      assert_response :see_other
      target = URI.parse(response.location)

      assert_equal ENV.fetch("PUBLIC_AUTH_SERVICE_URL"), target.host
      entry_ref = URI.decode_www_form(target.query).to_h.fetch("entry_ref")

      # Auth attaches the browser, and Visa normalizes the region before checking its nonce.
      assert_navigation_survives_speculation(
        target.to_s, navigation:, unchanged: -> { ClientAuthAdmissionBinding.find_by!(entry_ref:).status_id },
      )

      assert_response :see_other
      follow_redirect!(headers: navigation)

      assert_response :found
      follow_redirect!(headers: navigation)

      assert_response :see_other
      follow_redirect!(headers: navigation)

      assert_response :see_other

      assert_equal "/sign/in", URI.parse(response.location).path
      binding = ClientAuthAdmissionBinding.find_by!(entry_ref:)
      auth_session = ClientAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)
      subject = PublicId.generate
      if method == "passkey"
        auth_origin = "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}"
        ceremony = Digest::SHA256.hexdigest(entry_ref)
        options_fields = {
          :ceremony => ceremony,
          :identifier_type => "email",
          :email => "passkey-fixture@example.test",
          "cf-turnstile-response" => "fixture-token",
        }
        resolver = Object.new
        resolver.define_singleton_method(:call) do |**|
          PasskeySignInIdentityResolverQuery::Identity.new(subject_ref: subject)
        end
        PasskeySignInIdentityResolverQuery.stub(:new, -> { resolver }) do
          Turnstile::VerifierFactory.current.stub(:verify_for_ceremony, { "success" => true }) do
            post "#{auth_origin}/sign/in/passkey/options", params: options_fields,
                                                           headers: { "Accept" => "application/json" }

            assert_response :ok
            challenge_options = response.parsed_body
            flow_binding = response.headers.fetch("X-Auth-Flow-Binding")
            challenge_id = challenge_options.fetch("challenge_id")
            original_curfew = binding.curfew_at
            binding.update_column(:curfew_at, ClientAuthAdmissionBinding.database_now)
            post "#{auth_origin}/sign/in/passkey/options", params: options_fields,
                                                           headers: { "Accept" => "application/json" }

            assert_response :gone
            assert_not response.body.include?("challenge_id")

            assert_no_difference -> { SecurityConsumedJti.count } do
              post "#{auth_origin}/sign/in/passkey/verification",
                   params: { ceremony:, challenge_id:, assertion_json: "{}" }
            end

            assert_response :gone
            assert_not auth_session.reload.authentication_evidence_recorded?

            binding.update_column(:curfew_at, original_curfew)
            submit_passkey_assertion(auth_origin:, ceremony:, challenge_options:, subject:, flow_binding:)
          end
        end

        assert_redirected_to "#{auth_origin}/sign/oidc/handoff"
        assert_equal subject, auth_session.reload.authentication_subject_ref
      else
        auth_session.record_authentication_evidence!(method:, subject_ref: subject, authentication_epoch: 0)
      end
      handoff_url = "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}/sign/oidc/handoff"

      assert_navigation_survives_speculation(handoff_url, navigation:, unchanged: -> { auth_session.reload.status_id })

      assert_response :see_other
      assert_equal "/oidc/result", URI.parse(response.location).path
      assert_predicate auth_session.reload, :completed?

      assert_navigation_survives_speculation(
        response.location, navigation:, unchanged: -> { ClientOidcAuthorizationCode.count },
      )

      code = authorization_code_from_callback
      transaction = ClientOidcAuthorizationTransaction.find(binding.authorization_transaction_id)
      root = ClientToken.find_by!(public_id: transaction.browser_session_ref)

      assert_equal subject, transaction.actor_ref
      assert_equal expected_acr, transaction.acr
      assert_equal method, root.established_authentication_method

      if method == "passkey"
        session_lookup = OpBrowserSessionResolver.call(
          access_token: cookies[AuthenticationCookieName.access],
          request_host: OidcIssuer.host_for_resource_type("client"), resource_type: "client",
        )

        assert_equal root.id, session_lookup.root&.id, session_lookup.failure_reason.to_s

        exchange_passkey_code(
          code:, verifier:, proof_key:, proof_jwk:, thumbprint:, transaction:,
        )
      end
    end
  end

  { current: 303, stale: 303, inactive: 303, unavailable: 503 }.each do |condition, status|
    test "existing Visa App root admission checks Governance for #{condition} account evidence" do
      root = install_silent_browser_session
      fields = @fields.merge(
        "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
      )
      post "/oauth/par", params: fields

      assert_response :created
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
      get "/oauth/authorize", params: {
        client_id: BASE_CLIENT_ID, request_uri: response.parsed_body.fetch("request_uri"),
      }, headers: navigation

      assert_response :see_other
      assert_equal "/oauth/authorize/bootstrap", URI(response.location).path

      claims = {
        "exp" => 60.seconds.from_now.to_i,
        "result" => ((condition == :inactive) ? "not_active" : "verified"),
        "sub" => root.subject_public_id,
        "authentication_epoch" => root.authentication_epoch + ((condition == :stale) ? 1 : 0),
      }
      proof = ClientAuthApiClient::Result.new(
        status: ((condition == :unavailable) ? :unavailable : :verified), claims:, reason: nil,
      )
      calls = []
      api = Object.new
      api.define_singleton_method(:call) do |operation:, attributes:|
        calls << [operation, attributes]
        proof
      end
      ClientAuthApiClient.stub(:new, -> { api }) do
        follow_redirect!(headers: navigation)

        assert_response status
        if condition == :current
          assert_equal @fields.fetch("redirect_uri"), response.location.split("?", 2).first
          authorization = ClientOidcAuthorizationTransaction.find_by!(state: @fields.fetch("state"))

          assert_predicate authorization, :base_finalized?
          assert_equal root.public_id, authorization.browser_session_ref
        else
          if condition != :unavailable
            assert_not ClientOidcAuthorizationTransaction.find_by!(state: @fields.fetch("state")).base_finalized?
          end
          if condition != :unavailable
            assert_equal ENV.fetch("PUBLIC_AUTH_SERVICE_URL"), URI(response.location).host
            assert_equal "/ceremony", URI(response.location).path
          end
        end
      end

      assert_equal "admission_account_status", calls.first&.first
      assert_equal 1, calls.length
    end
  end

  test "Core App and Org use PAR for interactive and silent authorization" do
    [
      %w(PUBLIC_VISA_SERVICE_URL core-app-jp client),
      %w(PUBLIC_VISA_STAFF_URL core-org-jp operator),
    ].each do |host_env, client_id, resource_type|
      host! ENV.fetch(host_env)
      client = OidcClientRegistry.find!(client_id)
      redirect_uri = client.redirect_uris_by_realm.fetch(resource_type).first
      endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      [nil, "none"].each do |prompt|
        fields = @fields.merge(
          "client_id" => client_id, "redirect_uri" => redirect_uri,
          "state" => SecureRandom.urlsafe_base64(32),
          "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
        )
        fields["prompt"] = prompt if prompt
        post "/oauth/par", params: fields

        assert_response :created
        request_uri = response.parsed_body.fetch("request_uri")
        wrong_client = (resource_type == "client") ? BASE_CLIENT_ID : "base-org-ww"
        get "/oauth/authorize", params: { client_id: wrong_client, request_uri: }, headers: navigation

        assert_response :bad_request
        assert_nil response.location
        get "/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation

        assert_response :see_other
        target = URI(response.location)
        if target.host == request.host
          follow_redirect!(headers: navigation)

          assert_response :see_other
          target = URI(response.location)
        end
        if prompt
          assert_equal URI(redirect_uri).host, target.host
          assert_equal URI(redirect_uri).path, target.path
          returned = URI.decode_www_form(target.query).to_h

          assert_equal "login_required", returned.fetch("error")
          assert_equal fields.fetch("state"), returned.fetch("state")
        else
          assert_equal "/ceremony", target.path
          assert URI.decode_www_form(target.query).to_h.key?("entry_ref")
        end
      end
    end
  end

  test "prompt none with no Visa browser session returns login_required and creates no Auth admission" do
    assert_no_difference -> { ClientAuthAdmissionBinding.count } do
      assert_no_difference -> { ClientOidcAuthorizationCode.count } do
        result = silent_callback

        assert_equal "login_required", result.fetch("error")
        assert_not result.key?("code")
      end
    end
  end

  [
    ["client", "base-app-ww", "PUBLIC_VISA_SERVICE_URL", ClientOidcParReceipt],
    ["operator", "base-org-ww", "PUBLIC_VISA_STAFF_URL", OperatorOidcParReceipt],
  ].each do |resource_type, client_id, host_key, receipt_model|
    test "#{client_id} silent success stores a code free callback and binds the retry to its browser" do
      host = ENV.fetch(host_key)
      host! host
      install_silent_browser_session(resource_type:)
      endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
      callback = OidcClientRegistry.find!(client_id).redirect_uris_by_realm.fetch(resource_type).first
      post "/oauth/par", params: @fields.merge(
        "client_id" => client_id, "redirect_uri" => callback, "prompt" => "none",
        "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      )

      assert_response :created
      request_uri = response.parsed_body.fetch("request_uri")
      digest = BasePushedAuthorizationConsumer.reference_digest!(request_uri)
      navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
      params = { client_id:, request_uri: }

      get "/oauth/authorize", params:, headers: navigation
      follow_redirect!(headers: navigation) if URI(response.location).host == host

      assert_response :see_other
      code = URI.decode_www_form(URI(response.location).query).to_h.fetch("code")

      assert_not_empty code

      stored =
        receipt_model.with_connection do |connection|
          table = connection.quote_table_name(receipt_model.table_name)
          digest_hex = connection.quote(digest.unpack1("H*"))
          connection.select_value(
            "SELECT original_location FROM #{table} WHERE reference_digest = decode(#{digest_hex}, 'hex')",
          )
        end

      assert_equal(
        { "error" => "invalid_request_uri",
          "state" => @fields.fetch("state"),
          "iss" => OidcIssuer.for_resource_type(resource_type), },
        URI.decode_www_form(URI(stored).query).to_h,
      )
      assert_not_includes stored, code

      get "/oauth/authorize", params:, headers: navigation
      follow_redirect!(headers: navigation) if response.location && URI(response.location).host == host

      assert_response :see_other
      assert_equal stored, response.location

      foreign = open_session
      foreign.host!(host)
      foreign.https!
      foreign.get("/oauth/authorize", params:, headers: navigation)
      if foreign.response.location && URI(foreign.response.location).host == host
        foreign.follow_redirect!(headers: navigation)
      end

      assert_equal 400, foreign.response.status
      assert_nil foreign.response.location
    end
  end

  test "prompt none reuses the current Visa session and preserves the original authentication time" do
    root = install_silent_browser_session

    assert_no_difference -> { ClientToken.count } do
      assert_no_difference -> { ClientAuthAdmissionBinding.count } do
        result = silent_callback(max_age: 120)

        assert_match(/\A[A-Za-z0-9_-]{43}\z/, result.fetch("code"))
        transaction = ClientOidcAuthorizationTransaction.find_by!(state: @fields.fetch("state"))

        assert_predicate transaction, :base_finalized?
        assert_equal root.public_id, transaction.browser_session_ref
        assert_equal root.authentication_event_at, transaction.authenticated_at
        assert_equal "aal2", transaction.acr
      end
    end
  end

  test "normal interactive authorization reuses an eligible Visa root without an Auth ceremony" do
    root = install_silent_browser_session
    proof = ClientAuthApiClient::Result.new(
      status: :verified,
      claims: {
        "exp" => 60.seconds.from_now.to_i,
        "result" => "verified",
        "sub" => root.subject_public_id,
        "authentication_epoch" => root.authentication_epoch,
      }, reason: nil,
    )
    api = Minitest::Mock.new
    api.expect(:call, proof, [], operation: "admission_account_status", attributes: { sub: root.subject_public_id })

    assert_no_difference -> { ClientAuthAdmissionBinding.count } do
      assert_no_difference -> { ClientToken.count } do
        result = ClientAuthApiClient.stub(:new, -> { api }) { interactive_callback }

        assert_match(/\A[A-Za-z0-9_-]{43}\z/, result.fetch("code"))
        transaction = ClientOidcAuthorizationTransaction.find_by!(state: @fields.fetch("state"))

        assert_predicate transaction, :base_finalized?
        assert_equal root.public_id, transaction.browser_session_ref
        assert_equal root.authentication_event_at, transaction.authenticated_at
      end
    end
    api.verify
  end

  [
    ["prompt=login", { prompt: "login" }],
    ["an exceeded max_age", { max_age: 60 }],
  ].each do |description, request_options|
    test "normal interactive authorization sends #{description} through Auth" do
      install_silent_browser_session

      assert_difference -> { ClientAuthAdmissionBinding.count }, 1 do
        location = interactive_callback(**request_options)

        assert_equal "/ceremony", location.path
        assert_equal ENV.fetch("PUBLIC_AUTH_SERVICE_URL"), location.host
      end
      assert_not ClientOidcAuthorizationTransaction.find_by!(state: @fields.fetch("state")).base_finalized?
    end
  end

  test "prompt none refuses a session older than max_age without issuing a code" do
    install_silent_browser_session

    assert_no_difference -> { ClientOidcAuthorizationCode.count } do
      result = silent_callback(max_age: 60)

      assert_equal "login_required", result.fetch("error")
    end
  end

  test "prompt none refuses a Visa session revoked while its browser receives the bootstrap cookie" do
    root = install_silent_browser_session

    assert_no_difference -> { ClientOidcAuthorizationCode.count } do
      result = silent_callback { root.revoke! }

      assert_equal "login_required", result.fetch("error")
    end
  end

  test "PAR refuses a response type other than code without storing a request" do
    fields = @fields.merge(
      "response_type" => "id_token",
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    count = ClientOidcPushedRequest.count

    post "/oauth/par", params: fields

    assert_response :bad_request
    assert_equal "unsupported_response_type", response.parsed_body.fetch("error")
    assert_equal count, ClientOidcPushedRequest.count
  end

  test "PAR rejection logs the rejecting check without request values" do
    fields = @fields.merge(
      "max_age" => "",
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    messages = []

    Rails.logger.stub(:warn, ->(message) { messages << message }) do
      post "/oauth/par", params: fields
    end

    assert_response :bad_request
    assert_equal "invalid_request", response.parsed_body.fetch("error")
    event = messages.map { |message| JSON.parse(message) }.find { |entry| entry["event"] == "oidc.par.rejected" }

    assert event, "expected an oidc.par.rejected log line"
    data = event.fetch("data")

    assert_equal %w(app invalid_request bad_request), data.values_at("surface", "error", "status")
    assert_equal "OidcPushedAuthorizationRequestCoordinator::InvalidInput", data.fetch("reason")
    assert_match(/\Aoidc_pushed_authorization_request_coordinator\.rb:\d+:validate_fields!\z/, data.fetch("raised_in"))
    assert_not_includes messages.join, fields.fetch("client_assertion")
    assert_not_includes messages.join, fields.fetch("code_challenge")
  end

  test "PAR accepts only the Base App allowlisted scope" do
    fields = @fields.merge(
      "scope" => "openid profile",
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    count = ClientOidcPushedRequest.count

    post "/oauth/par", params: fields

    assert_response :bad_request
    assert_equal "invalid_scope", response.parsed_body.fetch("error")
    assert_equal count, ClientOidcPushedRequest.count
  end

  test "PAR rejects a client assertion with the wrong endpoint audience" do
    now = Time.current
    issuer_namespace = OidcClientRegistry.jwt_namespace_for(BASE_CLIENT_ID)
    wrong_endpoint_assertion = JitSecurityJwtKeyring.encode(
      {
        "iss" => BASE_CLIENT_ID,
        "sub" => BASE_CLIENT_ID,
        "aud" => @endpoint,
        "jti" => SecureRandom.uuid,
        "iat" => now.to_i,
        "exp" => (now + OidcClientAssertionJwt::TTL).to_i,
        "typ" => OidcClientAssertionJwt::TOKEN_TYPE,
      },
      typ: OidcClientAssertionJwt::TOKEN_TYPE,
      issuer_id: "oidc_client:#{issuer_namespace}",
    )
    fields = @fields.merge(
      "client_assertion" => wrong_endpoint_assertion,
    )
    count = ClientOidcPushedRequest.count

    post "/oauth/par", params: fields

    assert_response :unauthorized
    assert_equal "invalid_client", response.parsed_body.fetch("error")
    assert_equal count, ClientOidcPushedRequest.count
  end

  test "PAR rejects a replayed client assertion" do
    assertion = OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint)
    first_fields = @fields.merge("client_assertion" => assertion)

    post "/oauth/par", params: first_fields

    assert_response :created

    second_fields = @fields.merge(
      "state" => SecureRandom.urlsafe_base64(32, padding: false),
      "client_assertion" => assertion,
    )
    post "/oauth/par", params: second_fields

    assert_response :unauthorized
    assert_equal "invalid_client", response.parsed_body.fetch("error")
    assert_equal 1, ClientOidcPushedRequest.where(client_id: BASE_CLIENT_ID).count
  end

  test "PAR accepts a matching DPoP JWK and rejects a proof whose thumbprint differs from dpop_jkt" do
    dpop_key = OpenSSL::PKey::RSA.generate(3_072)
    dpop_jwk = JWT::JWK.new(dpop_key.public_key).export.stringify_keys
    dpop_jkt = JitSecurityJwtThumbprintCalculator.calculate(dpop_jwk)
    matching_fields = @fields.merge(
      "dpop_jkt" => dpop_jkt,
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    matching_proof = JWT.encode(
      {
        "htm" => "POST", "htu" => @endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.hex(24),
      },
      dpop_key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => dpop_jwk },
    )

    post "/oauth/par", params: matching_fields, headers: { "DPoP" => matching_proof }

    assert_response :created
    assert_equal 1, ClientOidcPushedRequest.where(client_id: BASE_CLIENT_ID).count

    mismatched_fields = @fields.merge(
      "state" => SecureRandom.urlsafe_base64(32, padding: false),
      "dpop_jkt" => Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false),
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    mismatched_proof = JWT.encode(
      {
        "htm" => "POST", "htu" => @endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.hex(24),
      },
      dpop_key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => dpop_jwk },
    )

    post "/oauth/par", params: mismatched_fields, headers: { "DPoP" => mismatched_proof }

    assert_response :bad_request
    assert_equal "invalid_dpop_proof", response.parsed_body.fetch("error")
    assert_equal 1, ClientOidcPushedRequest.where(client_id: BASE_CLIENT_ID).count
  end

  test "App and Org PAR bind DPoP from either parameter or proof and allow no PAR binding" do
    [
      ["app", "client", "base-app-ww", "PUBLIC_VISA_SERVICE_URL", ClientOidcPushedRequest],
      ["org", "operator", "base-org-ww", "PUBLIC_VISA_STAFF_URL", OperatorOidcPushedRequest],
    ].each do |surface, resource_type, client_id, host_key, pushed_request_model|
      host! ENV.fetch(host_key)
      endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
      key = OpenSSL::PKey::RSA.generate(3_072)
      jwk = JWT::JWK.new(key.public_key).export.stringify_keys
      thumbprint = JitSecurityJwtThumbprintCalculator.calculate(jwk)

      cases = [
        ["parameter only", true, false, thumbprint],
        ["proof only", false, true, thumbprint],
        ["matching parameter and proof", true, true, thumbprint],
        ["neither parameter nor proof", false, false, ""],
      ]
      cases.each do |description, include_jkt, include_proof, expected_jkt|
        fields = par_fields_for(client_id:, resource_type:).except("state", "nonce", "dpop_jkt")
        fields["state"] = SecureRandom.urlsafe_base64(32, padding: false)
        fields["nonce"] = SecureRandom.urlsafe_base64(32, padding: false)
        fields["dpop_jkt"] = thumbprint if include_jkt
        proof = make_par_dpop_proof(key, jwk, endpoint) if include_proof

        post "/oauth/par", params: fields, headers: (proof ? { "DPoP" => proof } : {})

        assert_response :created, "#{surface} #{description}"
        reference = response.parsed_body.fetch("request_uri").delete_prefix(
          OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX,
        )
        pending = pushed_request_model.find(Digest::SHA256.digest(reference))

        assert_equal expected_jkt, pending.dpop_jkt, "#{surface} #{description}"
      end

      mismatched_fields = par_fields_for(client_id:, resource_type:).merge(
        "dpop_jkt" => SecureRandom.urlsafe_base64(32),
      )
      mismatch_proof = make_par_dpop_proof(key, jwk, endpoint)
      before = pushed_request_model.where(client_id:).count

      post "/oauth/par", params: mismatched_fields, headers: { "DPoP" => mismatch_proof }

      assert_response :bad_request, "#{surface} mismatch"
      assert_equal "invalid_dpop_proof", response.parsed_body.fetch("error"), "#{surface} mismatch"
      assert_equal before, pushed_request_model.where(client_id:).count, "#{surface} mismatch allocation"

      invalid_fields = par_fields_for(client_id:, resource_type:).merge("dpop_jkt" => "not-a-thumbprint")

      post "/oauth/par", params: invalid_fields

      assert_response :bad_request, "#{surface} malformed explicit dpop_jkt"
      assert_equal "invalid_request", response.parsed_body.fetch("error"), "#{surface} malformed explicit dpop_jkt"
    end
  end

  test "App and Org PAR normalize omitted state nonce and dpop_jkt and enforce the nonce byte boundary" do
    [
      ["app", "client", "base-app-ww", "PUBLIC_VISA_SERVICE_URL", ClientOidcPushedRequest],
      ["org", "operator", "base-org-ww", "PUBLIC_VISA_STAFF_URL", OperatorOidcPushedRequest],
    ].each do |surface, resource_type, client_id, host_key, pushed_request_model|
      host! ENV.fetch(host_key)
      fields = par_fields_for(client_id:, resource_type:).except("state", "nonce", "dpop_jkt")

      post "/oauth/par", params: fields

      assert_response :created, "#{surface} omitted optional fields"
      reference = response.parsed_body.fetch("request_uri").delete_prefix(
        OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX,
      )
      pending = pushed_request_model.find(Digest::SHA256.digest(reference))

      assert_equal "", pending.state, "#{surface} omitted state sentinel"
      assert_equal "", pending.nonce, "#{surface} omitted nonce sentinel"
      assert_equal "", pending.dpop_jkt, "#{surface} omitted dpop_jkt sentinel"

      [
        [OidcPushedAuthorizationRequestCoordinator::MAX_NONCE_BYTES - 1, :created],
        [OidcPushedAuthorizationRequestCoordinator::MAX_NONCE_BYTES, :created],
        [OidcPushedAuthorizationRequestCoordinator::MAX_NONCE_BYTES + 1, :bad_request],
      ].each do |bytes, expected_status|
        boundary_fields = par_fields_for(client_id:, resource_type:).merge("nonce" => "n" * bytes)
        before = pushed_request_model.where(client_id:).count

        post "/oauth/par", params: boundary_fields

        assert_response expected_status, "#{surface} nonce bytes=#{bytes}"
        if expected_status == :created
          reference = response.parsed_body.fetch("request_uri").delete_prefix(
            OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX,
          )

          assert_equal bytes, pushed_request_model.find(Digest::SHA256.digest(reference)).nonce.bytesize
          assert_equal before + 1, pushed_request_model.where(client_id:).count
        else
          assert_equal "invalid_request", response.parsed_body.fetch("error")
          assert_equal before, pushed_request_model.where(client_id:).count
        end
      end
    end
  end

  test "PAR refuses duplicate form fields before authentication or allocation" do
    assertion = OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint)
    fields = @fields.merge("client_assertion" => assertion)
    body = URI.encode_www_form(fields) + "&client_id=#{BASE_CLIENT_ID}"
    count = ClientOidcPushedRequest.count

    post "/oauth/par", params: body, headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }

    assert_response :bad_request
    assert_equal "invalid_request", response.parsed_body.fetch("error")
    assert_equal count, ClientOidcPushedRequest.count
  end

  [0, 1, 3].each do |rotations|
    test "App step-up redeems a code with the original grant after #{rotations} root refresh rotations" do
      issued_root = install_silent_browser_session
      issued_root.update!(refresh_token_generation: 0)
      verifier = SecureRandom.urlsafe_base64(32)
      proof_key = OpenSSL::PKey::RSA.generate(3072)
      proof_jwk = JWT::JWK.new(proof_key.public_key).export.stringify_keys
      thumbprint = JitSecurityJwtThumbprintCalculator.calculate(proof_jwk)
      grant = create_app_step_up_grant(issued_root, thumbprint)
      grant.issue_refresh_token!(expires_at: 10.minutes.from_now)
      root = issued_root
      rotations.times { root = rotate_step_up_root(root) }

      assert_equal rotations, root.refresh_token_generation
      fields = step_up_binding_fields(root).merge(
        "code_challenge" => Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
        "dpop_jkt" => thumbprint,
      )
      transaction = prepare_app_step_up_transaction(fields, root, grant: grant.public_id)
      link = ClientOidcStepUpBinding.find(transaction.id)
      code = issue_verified_app_step_up_code(transaction, root)
      transaction.reload
      exchange = exchange_passkey_code(code:, verifier:, proof_key:, proof_jwk:, thumbprint:, transaction:)

      assert_equal grant.id, link.grant_id
      assert_equal issued_root.id, grant.reload.client_token_id
      assert_equal grant.public_id, ClientToken.parse_refresh_token(exchange.fetch("refresh_token")).first
    end
  end

  {
    "full reauthentication in the same family" => :reauthentication,
    "another refresh token family" => :family,
    "another device session" => :device,
    "another OIDC client" => :client,
    "a revoked grant" => :revoked,
    "a blank current root family" => :blank_current,
    "a blank issuance root family" => :blank_issued,
    "an issuance root from a future generation" => :future_generation,
  }.each do |description, mismatch|
    test "App step-up returns login_required for #{description}" do
      issued_root = install_silent_browser_session
      issued_root.update!(refresh_token_generation: 0)
      grant =
        if mismatch == :client
          OpAppGrant.create!(
            client_token_id: issued_root.id, oidc_client_id: "core-app-jp",
            authentication_epoch: issued_root.authentication_epoch,
          )
        else
          create_app_step_up_grant(issued_root, @fields.fetch("dpop_jkt"))
        end
      root = mismatched_step_up_root(issued_root, grant, mismatch)
      state, request_uri = post_step_up_par(step_up_binding_fields(root), grant: grant.public_id)
      consumer = BasePushedAuthorizationConsumer.new(
        client_id: BASE_CLIENT_ID, request_uri:, realm: "app",
        browser_nonce: SecureRandom.urlsafe_base64(32), step_up_session: -> { root },
      )
      location = URI(consumer.call)

      assert_equal "login_required", URI.decode_www_form(location.query).to_h.fetch("error")
      assert_not ClientOidcAuthorizationTransaction.exists?(state:)
    end
  end

  private

  def par_fields_for(client_id:, resource_type:)
    client = OidcClientRegistry.find!(client_id)
    endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
    @fields.merge(
      "client_id" => client_id,
      "redirect_uri" => client.redirect_uris_by_realm.fetch(resource_type).first,
      "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
    )
  end

  def make_par_dpop_proof(key, jwk, endpoint)
    JWT.encode(
      { "htm" => "POST", "htu" => endpoint, "iat" => Time.current.to_i, "jti" => SecureRandom.hex(24) },
      key,
      "PS256",
      { "typ" => "dpop+jwt", "jwk" => jwk },
    )
  end

  def authorization_code_from_callback
    assert_response :see_other
    callback = URI.parse(response.location)

    assert_equal @fields.fetch("redirect_uri"), callback.to_s.split("?", 2).first
    returned = URI.decode_www_form(callback.query).to_h
    code = returned.fetch("code")

    assert_match(/\A[A-Za-z0-9_-]{43}\z/, code)
    assert_equal @fields.fetch("state"), returned.fetch("state")
    assert_equal OidcIssuer.for_resource_type("client"), returned.fetch("iss")
    code
  end

  def assert_navigation_survives_speculation(url, navigation:, unchanged: nil)
    speculative = -> { get(url, headers: navigation.merge("Sec-Purpose" => "prefetch;prerender")) }
    unchanged ? assert_no_changes(unchanged, &speculative) : speculative.call

    assert_response :bad_request
    assert_nil response.location

    get(url, headers: navigation)
  end

  def silent_callback(max_age: nil)
    fields = @fields.merge(
      "prompt" => "none",
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    fields["max_age"] = max_age.to_s unless max_age.nil?
    post("/oauth/par", params: fields)

    assert_response :created
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    get(
      "/oauth/authorize", params: {
        client_id: BASE_CLIENT_ID, request_uri: response.parsed_body.fetch("request_uri"),
      }, headers: navigation,
    )

    assert_response :see_other
    if block_given?
      assert_equal "/oauth/authorize/bootstrap", URI(response.location).path
      yield
    end
    follow_redirect!(headers: navigation) if URI(response.location).path.end_with?("/bootstrap")

    assert_response :see_other
    assert_equal @fields.fetch("redirect_uri"), response.location.split("?", 2).first
    result = URI.decode_www_form(URI(response.location).query).to_h

    assert_equal @fields.fetch("state"), result.fetch("state")
    assert_equal OidcIssuer.for_resource_type("client"), result.fetch("iss")
    result
  end

  def interactive_callback(prompt: nil, max_age: nil)
    fields = @fields.merge(
      "client_assertion" => OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: @endpoint),
    )
    fields["prompt"] = prompt unless prompt.nil?
    fields["max_age"] = max_age.to_s unless max_age.nil?
    post("/oauth/par", params: fields)

    assert_response :created
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    get(
      "/oauth/authorize", params: {
        client_id: BASE_CLIENT_ID, request_uri: response.parsed_body.fetch("request_uri"),
      }, headers: navigation,
    )

    assert_response :see_other
    follow_redirect!(headers: navigation) if URI(response.location).path.end_with?("/bootstrap")

    assert_response :see_other
    location = URI(response.location)
    return location unless location.host == URI(@fields.fetch("redirect_uri")).host

    result = URI.decode_www_form(location.query).to_h

    assert_equal @fields.fetch("state"), result.fetch("state")
    assert_equal OidcIssuer.for_resource_type("client"), result.fetch("iss")
    result
  end

  def create_app_step_up_grant(root, thumbprint)
    OpAppGrant.create!(
      client_token_id: root.id, oidc_client_id: BASE_CLIENT_ID, authentication_epoch: root.authentication_epoch,
      dpop_jkt: thumbprint, oidc_jti: SecureRandom.uuid, oidc_scope: "openid",
      oidc_auth_time: root.authentication_event_at,
      oidc_acr: "aal2", oidc_amr: JSON.generate(["passkey"]), oidc_nonce: SecureRandom.urlsafe_base64(32),
      oidc_access_token_max_expires_at: 10.minutes.from_now, refresh_token_expires_at: 10.minutes.from_now,
    )
  end

  def step_up_authority_snapshot(root, grant)
    subject = root.subject_public_id
    [
      root.class.where(subject_public_id: subject).order(:id).map(&:attributes),
      root.device_session_record.class.where(subject_public_id: subject).order(:id).map(&:attributes),
      grant.class.where(subject_public_id: subject).order(:id).map(&:attributes),
    ]
  end

  def assert_existing_app_refresh(refresh, proof_key, proof_jwk)
    post_app_refresh(refresh, proof_key, proof_jwk)

    assert_response :ok
    assert_equal refresh, response.parsed_body.fetch("refresh_token")
  end

  def post_app_refresh(refresh, proof_key, proof_jwk)
    endpoint = OidcIssuer.token_endpoint("client")
    proof = JWT.encode(
      { htm: "POST", htu: endpoint, iat: Time.current.to_i, jti: SecureRandom.uuid },
      proof_key, "PS256", { typ: "dpop+jwt", jwk: proof_jwk },
    )
    post(
      endpoint, params: {
        grant_type: "refresh_token",
        client_id: BASE_CLIENT_ID,
        refresh_token: refresh,
        client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
        client_assertion: OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: endpoint),
      }, headers: { "DPoP" => proof },
    )
  end

  def assert_step_up_admission_refusal(fields, root, grant, resource_type, audit_model)
    client_id = fields.fetch("client_id")
    state = SecureRandom.urlsafe_base64(32)
    endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
    post(
      "/oauth/par", params: signed_step_up_par_fields(
        fields.merge(
          "state" => state, "client_assertion" => OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
        ),
      ),
    )

    assert_response :created
    request_uri = response.parsed_body.fetch("request_uri")
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    api = step_up_account_api(root, count: 1, security_mode_id: "unsupported")
    ClientAuthApiClient.stub(:new, ->(realm:) { api }) do
      get("/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation)

      assert_response :see_other
      follow_step_up_bootstrap(navigation)
    end
    api.verify
    callback = URI(response.location)
    params = URI.decode_www_form(callback.query).to_h

    assert_equal "/verification/oidc/callback", callback.path
    assert_equal ["unmet_authentication_requirements", state, OidcIssuer.for_resource_type(resource_type)],
                 params.values_at("error", "state", "iss")
    event = audit_model.where(client_id:, subject_ref: grant.subject_public_id, reason_code: "policy_refused").sole

    assert_equal Digest::SHA256.hexdigest(grant.public_id), event.session_id_digest
  end

  def assert_app_step_up_refused_in_advanced_mode(fields, root, grant)
    state, request_uri = post_step_up_par(fields)
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    api = step_up_account_api(root, count: 1)
    ClientAuthApiClient.stub(:new, app_proof_api_builder(api)) do
      get("/oauth/authorize", params: { client_id: BASE_CLIENT_ID, request_uri: }, headers: navigation)
      follow_step_up_bootstrap(navigation)
    end
    api.verify

    assert_response :see_other
    transaction = ClientOidcAuthorizationTransaction.find_by!(state:)
    ceremony = verified_step_up_ceremony(transaction, method: "totp")
    api = step_up_account_api(root, count: 1, security_mode_id: SecurityModeConfigurable::ADVANCED)
    ClientAuthApiClient.stub(:new, app_proof_api_builder(api)) do
      post("/verification/completion", params: { transaction_id: ceremony.transaction_id })
    end
    api.verify

    assert_response :see_other
    params = URI.decode_www_form(URI(response.location).query).to_h

    assert_equal ["unmet_authentication_requirements", state], params.values_at("error", "state")
    assert_not ClientOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    refusal = ClientStepUpAuditOutbox.find_by!(context_ref: ceremony.transaction_id, reason_code: "policy_refused")

    assert_equal Digest::SHA256.hexdigest(grant.public_id), refusal.session_id_digest
  end

  def rotate_step_up_root(root)
    result = root.class.rotate_refresh!(presented_refresh_digest: root.refresh_token_digest)

    assert_equal :rotated, result.fetch(:status)
    result.fetch(:token)
  end

  def step_up_binding_fields(root)
    callback = URI.parse(@fields.fetch("redirect_uri"))
    callback.path = AuthBoundaryAuthorityMap.step_up_callback_path_for(BASE_CLIENT_ID)
    @fields.merge(
      "step_up_subject" => root.subject_public_id, "redirect_uri" => callback.to_s,
      "claims" => OidcAuthorizeRequestResolver::STEP_UP_CLAIMS, "prompt" => "login",
    )
  end

  def mismatched_step_up_root(issued_root, grant, mismatch)
    case mismatch
    when :reauthentication
      now = ClientToken.database_now
      root = ClientToken.replace_current_for_reauthentication!(
        token: issued_root, authentication_event_at: now, established_authentication_method: "passkey", now:,
      ).fetch(:token)

      assert_equal issued_root.refresh_token_family_id, root.refresh_token_family_id
      root
    when :device
      install_silent_browser_session
    when :client
      issued_root
    when :revoked
      grant.update!(revoked_at: ClientToken.database_now)
      issued_root
    else
      root = rotate_step_up_root(issued_root)
      case mismatch
      when :family then root.update_columns(refresh_token_family_id: SecureRandom.uuid)
      when :blank_current then root.update_columns(refresh_token_family_id: "")
      when :blank_issued then issued_root.update_columns(refresh_token_family_id: nil)
      when :future_generation then issued_root.update_columns(refresh_token_generation: 2)
      end
      root
    end
  end

  def post_step_up_par(fields, resource_type: "client", grant: nil)
    client_id = fields.fetch("client_id")
    endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
    state = SecureRandom.urlsafe_base64(32)
    assertion = OidcClientAssertionJwt.issue(client_id:, token_url: endpoint)
    post(
      "/oauth/par",
      params: signed_step_up_par_fields(fields.merge("state" => state, "client_assertion" => assertion), grant:),
    )

    assert_response :created
    [state, response.parsed_body.fetch("request_uri")]
  end

  def prepare_app_step_up_transaction(fields, root, security_mode_id: nil, grant: nil)
    state, request_uri = post_step_up_par(fields, grant:)
    consumer = BasePushedAuthorizationConsumer.new(
      client_id: BASE_CLIENT_ID, request_uri:, realm: "app",
      browser_nonce: SecureRandom.urlsafe_base64(32), step_up_session: -> { root },
    )
    api = step_up_account_api(root, count: 1, security_mode_id:)
    ClientAuthApiClient.stub(:new, app_proof_api_builder(api)) { consumer.call }
    api.verify
    ClientOidcAuthorizationTransaction.find_by!(state:)
  end

  def assert_app_step_up_refused_after_stop(fields:, root:, verifier:, key:, jwk:)
    transaction = prepare_app_step_up_transaction(fields, root)
    code = issue_verified_app_step_up_code(transaction, root)

    OpAuthorityStopCommitter.stop_root(
      root:, cause: "revoke_others", principal_public_id: root.subject_public_id,
      authority_evidence_ref: "app-step-up-stop",
    )
    endpoint = OidcIssuer.token_endpoint("client")
    exchange =
      lambda do |nonce|
        claims = { htm: "POST", htu: endpoint, iat: Time.current.to_i, jti: SecureRandom.uuid }
        claims[:nonce] = nonce if nonce
        proof = JWT.encode(claims, key, "PS256", { typ: "dpop+jwt", jwk: })
        post(
          endpoint,
          params: {
            grant_type: "authorization_code",
            code:,
            code_verifier: verifier,
            redirect_uri: transaction.redirect_uri,
            client_id: BASE_CLIENT_ID,
            client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
            client_assertion: OidcClientAssertionJwt.issue(client_id: BASE_CLIENT_ID, token_url: endpoint),
          },
          headers: { "DPoP" => proof },
        )
      end
    exchange.call(nil)
    exchange.call(response.headers.fetch("DPoP-Nonce"))

    assert_response :bad_request
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
    assert_not response.parsed_body.key?("id_token")
  end

  def verified_step_up_ceremony(transaction, method:, binding_model: ClientOidcStepUpBinding)
    link = binding_model.includes(:step_up_ceremony_transaction).find(transaction.id)
    ceremony = link.step_up_ceremony_transaction
    ceremony.record_verification!(
      method:, aal: "aal1", phishing_resistant: method == "passkey", user_verified: method == "passkey",
      verified_at: ceremony.class.database_now, verified_credential_ref: "fixture-credential",
    )
    ceremony
  end

  def issue_verified_app_step_up_code(transaction, root)
    ceremony = verified_step_up_ceremony(transaction, method: "passkey")
    api = step_up_account_api(root, count: 1)
    location = ClientAuthApiClient.stub(:new, app_proof_api_builder(api)) { BaseStepUpCodeIssuer.call(ceremony:) }
    api.verify
    URI.decode_www_form(URI(location).query).to_h.fetch("code")
  end

  def reach_auth_step_up(fields, root, resource_type)
    client_id = fields.fetch("client_id")
    state = SecureRandom.urlsafe_base64(32)
    endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
    assertion = OidcClientAssertionJwt.issue(client_id:, token_url: endpoint)
    par = fields.merge("state" => state, "client_assertion" => assertion)
    post("/oauth/par", params: signed_step_up_par_fields(par))

    assert_response :created
    request_uri = response.parsed_body.fetch("request_uri")
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    api = step_up_account_api(root)
    ClientAuthApiClient.stub(:new, ->(realm:) { api }) do
      get("/oauth/authorize", params: { client_id:, request_uri: }, headers: navigation)
      5.times do
        break unless response.redirect?

        follow_redirect!(headers: navigation)
      end

      assert_response :ok
      assert_includes response.body, "/verification/cancellation"
      if resource_type == "client"
        assert_select "a.registration-method[href='/verification/totp']", count: 1
        assert_select "a.registration-method[href='/verification/email']", count: 1
      end
    end
    api.verify

    state
  end

  def assert_step_up_browser_cancellation(fields, root, grant, resource_type)
    state = reach_auth_step_up(fields, root, resource_type)
    client_id = fields.fetch("client_id")
    session[:pre_step_up_authentication_state] = "pre-step-up"
    post("/verification/cancellation")

    assert_response :see_other

    assert_nil session[:pre_step_up_authentication_state]
    auth_sid_cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"

    assert_cookie_deleted(auth_sid_cookie_name)
    callback = URI(response.location)
    params = URI.decode_www_form(callback.query).to_h

    assert_equal "/verification/oidc/callback", callback.path
    assert_equal ["access_denied", state, OidcIssuer.for_resource_type(resource_type)],
                 params.values_at("error", "state", "iss")
    assert_cancelled_step_up_record(resource_type:, grant:, state:, client_id:)
  end

  def prepare_org_step_up_transaction(fields, root)
    host!(ENV.fetch("PUBLIC_VISA_STAFF_URL"))
    state, request_uri = post_step_up_par(fields, resource_type: "operator")
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    api = step_up_account_api(root, count: 1)
    ClientAuthApiClient.stub(:new, app_proof_api_builder(api, expected_realm: :org)) do
      get("/oauth/authorize", params: { client_id: fields.fetch("client_id"), request_uri: }, headers: navigation)
      follow_step_up_bootstrap(navigation)
    end
    api.verify

    assert_response :see_other
    assert_equal "/verification/handoff", URI(response.location).path
    OperatorOidcAuthorizationTransaction.find_by!(state:)
  end

  def assert_org_step_up_completion_policy_refusal(fields, root, grant)
    transaction = prepare_org_step_up_transaction(fields, root)
    ceremony = verified_step_up_ceremony(transaction, method: "passkey", binding_model: OperatorOidcStepUpBinding)
    api = step_up_account_api(root, count: 1, security_mode_id: "unsupported")
    ClientAuthApiClient.stub(:new, app_proof_api_builder(api, expected_realm: :org)) do
      host!(ENV.fetch("PUBLIC_VISA_STAFF_URL"))
      post("/verification/completion", params: { transaction_id: ceremony.transaction_id })
    end
    api.verify

    assert_response :see_other
    callback = URI(response.location)
    params = URI.decode_www_form(callback.query).to_h
    refusal = OperatorStepUpAuditOutbox.find_by!(context_ref: ceremony.transaction_id, reason_code: "policy_refused")

    assert_equal "/verification/oidc/callback", callback.path
    assert_equal ["unmet_authentication_requirements", transaction.state], params.values_at("error", "state")
    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    assert_equal Digest::SHA256.hexdigest(grant.public_id), refusal.session_id_digest
  end

  def follow_step_up_bootstrap(navigation)
    return unless response.redirect?

    query = URI(response.location).query
    follow_redirect!(headers: navigation) if query && URI.decode_www_form(query).map(&:first) == ["ticket"]
  end

  def assert_org_auth_step_up_policy_refusal(fields, root, grant)
    transaction = prepare_org_step_up_transaction(fields, root)
    link = OperatorOidcStepUpBinding.includes(:step_up_ceremony_transaction).find(transaction.id)
    ceremony = link.step_up_ceremony_transaction
    ceremony.update!(allowed_methods: "totp")
    _, sid = OperatorAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "step_up_handoff", step_up_ceremony_transaction_ref: ceremony.transaction_id,
    )
    host!(ENV.fetch("PUBLIC_AUTH_STAFF_URL"))
    cookie_name = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    post("/verification/passkey/options", headers: { "HTTP_COOKIE" => "#{cookie_name}=#{sid}" })

    assert_response :see_other
    params = URI.decode_www_form(URI(response.location).query).to_h

    assert_equal ["unmet_authentication_requirements", transaction.state], params.values_at("error", "state")
    assert_predicate ceremony.reload, :canceled?
    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: transaction.id)
    refusal = OperatorStepUpAuditOutbox.find_by!(context_ref: ceremony.transaction_id, reason_code: "policy_refused")

    assert_equal Digest::SHA256.hexdigest(grant.public_id), refusal.session_id_digest
  end

  def assert_cancelled_step_up_record(resource_type:, grant:, state:, client_id:)
    transaction_model, code_model, audit_model =
      if resource_type == "client"
        [ClientOidcAuthorizationTransaction, ClientOidcAuthorizationCode, ClientStepUpAuditOutbox]
      else
        [OperatorOidcAuthorizationTransaction, OperatorOidcAuthorizationCode, OperatorStepUpAuditOutbox]
      end
    transaction = transaction_model.find_by!(state:)

    assert_not code_model.exists?(transaction_id: transaction.id)
    event = audit_model.where(client_id:, subject_ref: grant.subject_public_id, reason_code: "user_cancelled").sole

    assert_equal Digest::SHA256.hexdigest(grant.public_id), event.session_id_digest
  end

  def assert_step_up_audit(model, grant, transaction)
    events = model.where(subject_ref: grant.subject_public_id, client_id: transaction.client_id).order(:id)

    assert_equal %w(step_up.requested step_up.committed), events.pluck(:event_type)
    assert_equal %w(requested completed), events.pluck(:reason_code)
    assert_equal [Digest::SHA256.hexdigest(grant.public_id)], events.pluck(:session_id_digest).uniq
    assert_equal 1, events.distinct.count(:context_ref)
  end

  def assert_app_step_up_cookie_lifetime(binding, ceremony)
    admitted = ClientAuthCeremonySession.find(binding.reload.admitted_auth_ceremony_session_id)
    cookie = Array(response.headers["Set-Cookie"]).find { |header| header.start_with?("__Host-auth_sid=") }
    expires = cookie.to_s[/; expires=([^;]+)/i, 1]
    expected_expiry = [ceremony.expires_at, binding.curfew_at, admitted.created_at + AuthCeremonySession::DEFAULT_TTL].min
    after_handoff_expiry = binding.expires_at + 1.second

    assert_predicate expires, :present?
    assert_includes cookie.to_s.split(";").drop(1).map { |attribute| attribute.strip.downcase }, "secure"
    assert_equal expected_expiry.to_i, Time.httpdate(expires).to_i
    assert_equal expected_expiry, admitted.expires_at
    assert_operator after_handoff_expiry, :<, admitted.expires_at
    after_handoff_expiry
  end

  def complete_step_up(root:, navigation:, realm:, options_at: nil)
    if options_at
      JitSessionCookieConfig.stub(:force_secure?, true) do
        verify_step_up_passkey(root:, realm:, options_at:)
      end
    else
      verify_step_up_passkey(root:, realm:)
    end

    assert_response :see_other
    completion = response.location
    follow_redirect!(headers: navigation)
    if response.redirect?
      completion = response.location
      follow_redirect!(headers: navigation)
    end

    assert_response :ok
    assert_step_up_completion_form_target(realm)
    visa_session = session.to_hash.except(BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY)
    root_access_cookie = cookies[AuthenticationCookieName.access]

    api = step_up_account_api(root, count: 1)
    ClientAuthApiClient.stub(:new, app_proof_api_builder(api, expected_realm: realm)) do
      post(completion.split("?").first, params: URI.decode_www_form(URI(completion).query).to_h)
    end
    api.verify

    assert_response :see_other
    [URI.decode_www_form(URI(response.location).query).to_h.fetch("code"), root_access_cookie, visa_session]
  end

  def verify_step_up_passkey(root:, realm:, options_at: nil)
    auth_surface = ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(realm)
    auth_origin = JumpRtSurface.issuer_origin(auth_surface)
    request_options =
      -> { post("#{auth_origin}/verification/passkey/options", headers: { "Accept" => "application/json" }) }
    if options_at
      ClientAuthCeremonySession.stub(:database_now, options_at) { request_options.call }
    else
      request_options.call
    end

    assert_response :ok
    submit_passkey_assertion(
      auth_origin:, ceremony: nil, challenge_options: response.parsed_body,
      subject: root.subject_public_id, step_up: true, realm:,
    )
  end

  def assert_step_up_completion_form_target(realm)
    forms =
      response.headers.fetch("Content-Security-Policy").split(";").find { |item|
        item.strip.start_with?("form-action ")
      }
    client_id = (realm == :app) ? BASE_CLIENT_ID : "base-org-ww"
    callback =
      OidcClientRegistry.find!(client_id).redirect_uris.find { |uri|
        URI(uri).path == "/verification/oidc/callback"
      }

    assert_includes forms.split, URI(callback).origin
  end

  def signed_step_up_par_fields(fields, grant: nil)
    subject = fields["step_up_subject"]
    return fields unless subject

    client_id = fields.fetch("client_id")
    resource_type = (client_id == "base-org-ww") ? "operator" : "client"
    root_model, grant_model, root_key =
      (resource_type == "operator") ? [OperatorToken, OpOrgGrant, :operator_token_id] :
      [ClientToken, OpAppGrant, :client_token_id]
    root = root_model.where(subject_public_id: subject).order(id: :desc).first
    grant ||= grant_model.find_by(root_key => root.id, :oidc_client_id => client_id)&.public_id if root
    expectation = OidcClientAssertionStepUpExpectationValue.new(grant: grant || subject, subject:)
    fields.except("step_up_subject").merge(
      "client_assertion" => OidcClientAssertionJwt.issue(
        client_id:, token_url: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
        step_up_expectation: expectation,
      ),
    )
  end

  def step_up_account_api(root, count: 4, security_mode_id: nil, available_methods: %w(passkey email_otp totp))
    security_mode_id ||= root.is_a?(OperatorToken) ? SecurityModeConfigurable::ADVANCED : SecurityModeConfigurable::NORMAL
    proof = ClientAuthApiClient::Result.new(
      status: :verified, reason: nil, claims: {
        "result" => "verified",
        "exp" => 60.seconds.from_now.to_i,
        "sub" => root.subject_public_id,
        "authentication_epoch" => root.authentication_epoch,
        "security_mode_id" => security_mode_id,
        **(root.is_a?(ClientToken) ? { "available_methods" => available_methods } : {}),
      },
    )
    api = Minitest::Mock.new
    count.times do
      api.expect(:call, proof, [], operation: "step_up_account_status", attributes: { sub: root.subject_public_id })
    end
    api
  end

  def install_silent_browser_session(resource_type: "client")
    token_model = (resource_type == "client") ? ClientToken : OperatorToken
    subject = (resource_type == "client") ? PublicId.generate : "0123456789ABCDEF"
    now = token_model.database_now
    root = token_model.create!(
      subject_public_id: subject, authentication_epoch: 0,
      authentication_event_at: now - 90.seconds, established_authentication_method: "passkey",
      root_login_established_at: now, created_at: now,
    )
    root.rotate_refresh_token!
    access_token = SecurityJwtAuthAccessTokenCodec.encode(
      nil,
      host: OidcIssuer.host_for_resource_type(resource_type),
      resource_type:, subject: root.subject_public_id,
      session_public_id: root.device_session_record.public_id,
      oidc_jti: root.oidc_jti,
      expires_at: now + 5.minutes,
      acr: "aal2", amr: ["passkey"], auth_time: root.authentication_event_at,
      authentication_context: root.strict_authentication_context_value.to_s,
      jwt_issuer_id: OidcIssuer.jwt_issuer_id_for_resource_type(resource_type),
    )
    session_lookup = OpBrowserSessionResolver.call(
      access_token:, request_host: OidcIssuer.host_for_resource_type(resource_type), resource_type:,
    )

    assert_equal root.id, session_lookup.root&.id, session_lookup.failure_reason.to_s

    cookies[AuthenticationCookieName.access] = access_token
    root
  end

  def submit_passkey_assertion(
    auth_origin:, ceremony:, challenge_options:, subject:, step_up: false, realm: :app, flow_binding: nil
  )
    client = webauthn_fake_client(origin: auth_origin)
    credential = fake_credential_record_attrs(client)
    user_handle = SecureRandom.random_bytes(32)
    assertion = fake_assertion(
      client, challenge: challenge_options.fetch("options").fetch("challenge"),
              user_handle:, sign_count: 1,
    ).slice("id", "rawId", "response", "type")
    record_key = OpenSSL::PKey::RSA.generate(3072)
    operations = []
    operation =
      lambda do |operation:, attributes:|
        operations << operation

        if operation == "step_up_account_status"
          assert_equal subject, attributes.fetch(:sub)
        else
          assert_equal assertion.fetch("rawId"), attributes.fetch(:credential_id)
        end
        claims = passkey_governance_claims(operation, attributes, subject:, credential:, user_handle:, realm:)
        ClientAuthApiClient::Result.new(status: :verified, claims:, reason: nil)
      end
    api = Struct.new(:operation) do
      def call(**args) = operation.call(**args)
    end.new(operation)
    session[:pre_step_up_authentication_state] = "pre-step-up" if step_up

    BaseAppH3DevelopmentKeys.stub(:record_private_key, record_key) do
      ClientAuthApiClient.stub(:new, app_proof_api_builder(api, expected_realm: realm)) do
        path = step_up ? "/verification/passkey" : "/sign/in/passkey/verification"
        fields = { challenge_id: challenge_options.fetch("challenge_id"), assertion_json: assertion.to_json }
        fields[:ceremony] = ceremony unless step_up
        query = flow_binding.present? ? "?#{{ fb: flow_binding }.to_query}" : ""
        post("#{auth_origin}#{path}#{query}", params: fields)
      end
    end

    expected =
      if step_up
        %w(credential_lookup step_up_account_status credential_commit step_up_account_status)
      else
        %w(credential_lookup credential_commit)
      end

    assert_equal expected, operations
    return unless step_up

    assert_nil session[:pre_step_up_authentication_state]
    assert_cookie_deleted(JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid")
  end

  def passkey_governance_claims(operation, attributes, subject:, credential:, user_handle:, realm:)
    case operation
    when "step_up_account_status"
      mode = (realm == :org) ? SecurityModeConfigurable::ADVANCED : SecurityModeConfigurable::NORMAL
      {
        "result" => "verified",
        "sub" => subject,
        "authentication_epoch" => 0,
        "security_mode_id" => mode,
      }
    when "credential_lookup"
      record = sign_test_credential(subject, credential, user_handle, realm)
      { "result" => "credential", "sub" => subject, "credential_record" => record, "sign_count" => 0 }
    when "credential_commit"
      assert_equal subject, attributes.fetch(:sub)
      assert attributes.fetch(:user_verified)
      assert attributes.fetch(:user_present)
      { "result" => "verified", "sub" => subject, "authentication_epoch" => 0 }
    else
      flunk("unexpected Governance operation")
    end
  end

  def sign_test_credential(subject, credential, user_handle, realm)
    fields = {
      credential_id: credential.fetch(:webauthn_id),
      public_key: credential.fetch(:public_key),
      user_handle: Base64.urlsafe_encode64(user_handle, padding: false),
      backup_eligible: false,
      sign_count: 0,
    }
    return BaseAppH3CredentialRecord.issue(subject:, **fields) if realm == :app

    fields[:public_key] = Base64.urlsafe_decode64(fields.fetch(:public_key))
    ClientAuthCredentialRecordJwt.issue(sub: subject, realm:, **fields)
  end

  def app_proof_api_builder(api, expected_realm: :app)
    lambda do |realm:|
      assert_equal expected_realm, realm
      api
    end
  end

  def exchange_passkey_code(code:, verifier:, proof_key:, proof_jwk:, thumbprint:, transaction:)
    resource_type = (transaction.surface == "org") ? "operator" : "client"
    client_id = transaction.client_id
    endpoint = OidcIssuer.token_endpoint(resource_type)
    fields = {
      grant_type: "authorization_code",
      code:,
      code_verifier: verifier,
      redirect_uri: transaction.redirect_uri,
      client_id:,
      client_assertion_type: OidcClientAssertionJwt::ASSERTION_TYPE,
    }
    assert_step_up_code_refused_in_other_realm(fields, transaction) if transaction.intent == "step_up"
    send_exchange =
      lambda do |nonce, code_verifier = verifier, key = proof_key, jwk = proof_jwk|
        claims = { htm: "POST", htu: endpoint, iat: Time.current.to_i, jti: SecureRandom.uuid }
        claims[:nonce] = nonce if nonce
        proof = JWT.encode(claims, key, "PS256", { typ: "dpop+jwt", jwk: })
        post(
          endpoint, params: fields.merge(
            code_verifier:, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
          ), headers: { "DPoP" => proof },
        )
      end
    send_exchange.call(nil)

    assert_response :bad_request
    assert_equal "use_dpop_nonce", response.parsed_body.fetch("error")

    nonce = response.headers.fetch("DPoP-Nonce")
    nonce = assert_exchange_bindings(send_exchange, nonce, verifier) if transaction.intent == "step_up"
    send_exchange.call(nonce)

    assert_response :ok
    exchange = response.parsed_body

    assert_exchanged_passkey_tokens(transaction, thumbprint)
    assert_passkey_code_replay(send_exchange, transaction, verifier)
    exchange
  end

  def assert_passkey_code_replay(send_exchange, transaction, verifier)
    if transaction.intent == "step_up"
      send_exchange.call(nil)

      assert_equal "use_dpop_nonce", response.parsed_body.fetch("error")
      send_exchange.call(response.headers.fetch("DPoP-Nonce"))

      assert_response :bad_request
      assert_equal "invalid_grant", response.parsed_body.fetch("error")
      return
    end

    issuance = ClientOidcGrantIssuance.find(transaction.id)
    grant = OpAppGrant.find(issuance.grant_id)
    send_exchange.call(nil)

    assert_exchange_bindings(send_exchange, response.headers.fetch("DPoP-Nonce"), verifier)

    assert_not grant.reload.revoked?
    assert_app_replay_cutoff(send_exchange, transaction, grant)
  end

  def assert_app_replay_cutoff(send_exchange, transaction, grant)
    cutoff = ClientOidcAuthorizationCode.find_by!(transaction_id: transaction.id).expires_at + 15.minutes
    tick = Rational(1, 1_000_000)
    endpoint = OidcIssuer.token_endpoint("client")
    [cutoff, cutoff + tick, cutoff - tick].each do |decision_time|
      nonce = DpopNonceService.generate(resource_type: "client", jkt: grant.dpop_jkt, htm: "POST", htu: endpoint)
      ClientOidcAuthorizationTransaction.stub(:database_now, decision_time) { send_exchange.call(nonce) }

      assert_response :bad_request
      assert_equal "invalid_grant", response.parsed_body.fetch("error")
      assert_equal decision_time < cutoff, grant.reload.revoked?
    end

    assert_predicate ClientToken.find_by!(public_id: transaction.browser_session_ref), :currently_usable?
  end

  def assert_step_up_code_refused_in_other_realm(fields, transaction)
    client_id, resource_type = (transaction.surface == "org") ? [BASE_CLIENT_ID, "client"] : ["base-org-ww", "operator"]
    endpoint = OidcIssuer.token_endpoint(resource_type)
    post(
      endpoint, params: fields.merge(
        client_id:, client_assertion: OidcClientAssertionJwt.issue(client_id:, token_url: endpoint),
      ),
    )

    assert_response :bad_request
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
  end

  def assert_exchange_bindings(send_exchange, nonce, verifier)
    foreign_key = OpenSSL::PKey::RSA.generate(3072)
    foreign_jwk = JWT::JWK.new(foreign_key.public_key).export.stringify_keys
    send_exchange.call(nil, verifier, foreign_key, foreign_jwk)

    assert_response :bad_request
    assert_equal "invalid_dpop_proof", response.parsed_body.fetch("error")

    send_exchange.call(nonce, SecureRandom.urlsafe_base64(32))

    assert_response :bad_request
    assert_equal "invalid_grant", response.parsed_body.fetch("error")
    send_exchange.call(nil)

    assert_equal "use_dpop_nonce", response.parsed_body.fetch("error")
    response.headers.fetch("DPoP-Nonce")
  end

  def assert_exchanged_passkey_tokens(transaction, thumbprint)
    tokens = response.parsed_body

    assert_equal "DPoP", tokens.fetch("token_type")
    if transaction.intent == "step_up" && transaction.surface == "org"
      assert_not tokens.key?("refresh_token")
      assert_not tokens.key?("refresh_token_expires_in")
    else
      assert_predicate tokens.fetch("refresh_token"), :present?
      assert_operator tokens.fetch("refresh_token_expires_in"), :>, 0
    end
    access_claims, = JWT.decode(tokens.fetch("access_token"), nil, false)
    id_claims, = JWT.decode(tokens.fetch("id_token"), nil, false)

    assert_equal thumbprint, access_claims.fetch("cnf").fetch("jkt")
    assert_equal transaction.actor_ref, id_claims.fetch("sub")
    assert_equal transaction.nonce, id_claims.fetch("nonce")
    acr = (transaction.intent == "step_up") ? OidcAuthorizeRequestResolver::STEP_UP_ACR : "aal2"

    assert_equal acr, id_claims.fetch("acr")
    assert_predicate transaction.reload.authorization_grant_redeemed_at, :present?
  end
end
