# frozen_string_literal: true

require "test_helper"

class Visa::Org::PushedAuthorizationNavigationTest < ActionController::TestCase
  tests Visa::Org::Oauth::AuthorizationsController
  self.fixture_table_names = []

  CLIENT_ID = "base-org-ww"

  setup do
    @request.host = ENV.fetch("PUBLIC_VISA_STAFF_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
  end

  test "the same Org browser consumes PAR once and retries its original Auth handoff" do
    pending, params = push_request
    bind_browser

    get :show, params: params

    assert_response :see_other
    handoff = URI(response.location)

    assert_equal ENV.fetch("PUBLIC_AUTH_STAFF_URL"), handoff.host
    assert_equal "/ceremony_bindings", handoff.path
    ref = URI.decode_www_form(handoff.query).to_h.fetch("entry_ref")
    binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: ref)
    receipt = OperatorOidcParReceipt.find(pending.id)

    assert_equal receipt.transaction_id, binding.authorization_transaction_id
    assert_not OperatorOidcPushedRequest.exists?(pending.id)

    get :show, params: params

    assert_redirected_to handoff.to_s

    bind_browser
    get :show, params: params

    assert_response :bad_request
    assert_nil response.location
  end

  test "Org bootstrap without browser proof leaves PAR unspent and rejects prefetch" do
    pending, params = push_request
    get :show, params: params

    assert_response :see_other
    bootstrap = URI(response.location)

    assert_equal @request.host, bootstrap.host
    assert_equal "/oauth/authorize", bootstrap.path
    assert_equal ["ticket"], URI.decode_www_form(bootstrap.query).map(&:first)
    assert OperatorOidcPushedRequest.exists?(pending.id)
    assert_not OperatorOidcParReceipt.exists?(pending.id)

    bind_browser
    @request.headers["Sec-Purpose"] = "prefetch;prerender"
    get :show, params: params

    assert_response :bad_request
    assert OperatorOidcPushedRequest.exists?(pending.id)
  end

  test "silent Org authorization returns login_required with state and issuer without a root" do
    pending, params = push_request(prompt: "none")
    bind_browser
    get :show, params: params

    assert_response :see_other
    callback = URI(response.location)

    assert_equal pending.redirect_uri, callback.to_s.split("?").first
    assert_equal(
      { "error" => "login_required", "state" => pending.state, "iss" => pending.issuer },
      URI.decode_www_form(callback.query).to_h,
    )
    receipt = OperatorOidcParReceipt.find(pending.id)

    assert_not OperatorOidcAuthorizationCode.exists?(transaction_id: receipt.transaction_id)
  end

  test "silent Org authorization issues one code from the current passkey root" do
    pending, params = push_request(prompt: "none")
    bind_browser
    now = OperatorToken.database_now
    root = OperatorToken.create!(
      subject_public_id: "0123456789ABCDEF", authentication_epoch: 0,
      authentication_event_at: now - 1.minute, established_authentication_method: "passkey",
      root_login_established_at: now, created_at: now,
    )
    root.rotate_refresh_token!

    @controller.stub(:current_session, root) do
      assert_no_difference -> { OperatorToken.count } do
        get :show, params: params
      end
    end

    assert_response :see_other
    returned = URI.decode_www_form(URI(response.location).query).to_h
    receipt = OperatorOidcParReceipt.find(pending.id)
    grant_code = OperatorOidcAuthorizationCode.find_by!(transaction_id: receipt.transaction_id)

    assert_equal pending.issuer, returned.fetch("iss")
    assert_equal pending.state, returned.fetch("state")
    assert_equal Digest::SHA256.digest(returned.fetch("code")), grant_code.code_digest
    transaction = OperatorOidcAuthorizationTransaction.find(receipt.transaction_id)

    assert_equal root.authentication_event_at, transaction.authenticated_at
    assert_equal root.public_id, transaction.browser_session_ref
  end

  private

  def bind_browser
    session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY] = SecureRandom.urlsafe_base64(32)
  end

  def push_request(prompt: "omitted")
    reference = SecureRandom.urlsafe_base64(32)
    now = OperatorOidcPushedRequest.database_now
    pending = OperatorOidcPushedRequest.create!(
      reference_digest: Digest::SHA256.digest(reference), issuer: OidcIssuer.for_resource_type("operator"),
      realm: "org", client_id: CLIENT_ID, redirect_uri: OidcClientRegistry.find!(CLIENT_ID).redirect_uris.first,
      scope: "openid", state: SecureRandom.urlsafe_base64(32), nonce: SecureRandom.urlsafe_base64(32),
      dpop_jkt: "j" * 43, code_challenge: "c" * 43, code_challenge_method: "S256", prompt:, max_age: -1,
      created_at: now, expires_at: now + 60.seconds,
    )
    request_uri = "#{OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX}#{reference}"
    [pending, { client_id: CLIENT_ID, request_uri: }]
  end
end
