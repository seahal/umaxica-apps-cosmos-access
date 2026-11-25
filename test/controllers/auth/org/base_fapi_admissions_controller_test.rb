# frozen_string_literal: true

require "test_helper"

class OrgBaseFapiAdmissionsControllerTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  NAVIGATION = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }.freeze

  test "Org admission rotates the Auth cookie only after Visa browser confirmation" do
    browser_nonce = SecureRandom.urlsafe_base64(32)
    transaction = issue_authorization_request
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil,
    )
    binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    auth_host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    host! auth_host
    https!

    %w(prefetch prerender prefetch;prerender).each do |purpose|
      get "/ceremony_bindings", params: { entry_ref: handoff.reference },
                                headers: NAVIGATION.merge("Sec-Purpose" => purpose)

      assert_response :bad_request
      assert_predicate binding.reload, :issued?
      assert_nil response.headers["Set-Cookie"]
    end

    get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: NAVIGATION

    assert_response :see_other
    assert_predicate binding.reload, :attached?
    assert_not binding.confirmed?
    location = URI(response.location)

    assert_equal ENV.fetch("PUBLIC_VISA_STAFF_URL"), location.host
    assert_equal "/ceremony_bindings/#{binding.confirmation_ref}/confirmation", location.path
    follow_redirect!(headers: NAVIGATION.dup)

    assert_response :found
    follow_redirect!(headers: NAVIGATION.dup)

    assert_response :bad_request
    assert_not binding.reload.confirmed?

    binding.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "org", entry_ref: binding.entry_ref,
        nonce: browser_nonce,
      ),
    )
    get "https://#{auth_host}/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: NAVIGATION

    assert_response :see_other
    assert_equal "/sign/in", URI(response.location).path
    assert_predicate binding.reload, :redeemed?
    auth_session = OperatorAuthCeremonySession.find(binding.admitted_auth_ceremony_session_id)

    assert_predicate auth_session, :admitted?
    assert_not auth_session.authentication_evidence_recorded?
    assert_equal transaction.transaction_id, auth_session.authorization_transaction_ref
    assert_not_equal binding.auth_ceremony_session_id, auth_session.id

    follow_redirect!(headers: NAVIGATION.dup)

    assert_response :ok
    assert_select "a[href=?]", new_auth_org_sign_in_passkey_path
    get new_auth_org_sign_in_passkey_path, headers: NAVIGATION

    assert_response :ok
    assert_select "form[action=?]", auth_org_sign_in_passkey_verification_path
    get auth_org_sign_oidc_handoff_path, headers: NAVIGATION

    assert_response :bad_request
    assert_predicate auth_session.reload, :admitted?

    auth_session.record_passkey_evidence!(subject_ref: "2" * 16, authentication_epoch: 1)
    get auth_org_sign_oidc_handoff_path, headers: NAVIGATION

    assert_response :see_other
    result_url = URI(response.location)

    assert_equal ENV.fetch("PUBLIC_VISA_STAFF_URL"), result_url.host
    assert_equal "/oidc/result", result_url.path
    assert_predicate auth_session.reload, :completed?
    assert_equal "2" * 16, transaction.reload.actor_ref

    assert_finalized_operator_result(result_url, transaction, binding)
  end

  test "Org handoff refusal uses Org-specific copy" do
    host! ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    https!

    get auth_org_sign_oidc_handoff_path, headers: NAVIGATION

    assert_response :bad_request
    assert_equal I18n.t("sign.org.authentication.operation_unavailable"), response.body
  end

  test "Org passkey options issues no challenge at or after the admission curfew" do
    [0, 1].each do |offset|
      browser_nonce = SecureRandom.urlsafe_base64(32)
      transaction = issue_authorization_request
      handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
        transaction:, base_browser_nonce: browser_nonce, base_token: nil,
      )
      binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
      host! ENV.fetch("PUBLIC_AUTH_STAFF_URL")
      https!

      get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: NAVIGATION

      assert_response :see_other
      binding.reload.confirm_base!(
        base_token: nil,
        browser_digest: AuthAdmissionBinding.browser_digest(
          surface: "org", entry_ref: binding.entry_ref, nonce: browser_nonce,
        ),
      )
      get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: NAVIGATION

      assert_response :see_other
      ceremony = OperatorAuthCeremonySession.find(binding.reload.admitted_auth_ceremony_session_id)
      observed_at = binding.curfew_at + offset.seconds

      binding.class.stub(:database_now, observed_at) do
        ceremony.class.stub(:database_now, observed_at) do
          post auth_org_sign_in_passkey_options_path, headers: { "Accept" => "application/json" }
        end
      end

      assert_response :bad_request
      assert_equal I18n.t("sign.org.authentication.operation_unavailable"), response.body
      assert_nil session[Webauthn::ChallengeStore::SESSION_KEY]
      assert_predicate binding.reload, :redeemed?
      assert_predicate ceremony.reload, :admitted?
      assert_not_includes response.headers["Set-Cookie"].to_s, "auth_sid="
    end
  end

  test "redeeming a new admission resets stale ceremony keys from the session" do
    browser_nonce = SecureRandom.urlsafe_base64(32)
    transaction = issue_authorization_request
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction:, base_browser_nonce: browser_nonce, base_token: nil,
    )
    binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    auth_host = ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    host! auth_host
    https!

    get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: NAVIGATION

    assert_response :see_other
    binding.reload.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "org", entry_ref: binding.entry_ref, nonce: browser_nonce,
      ),
    )

    get "/ceremony_bindings", params: { entry_ref: handoff.reference }, headers: NAVIGATION

    assert_response :see_other
    follow_redirect!(headers: NAVIGATION.dup)

    assert_response :ok
    post auth_org_sign_in_passkey_options_path,
         params: { identifier_type: "email", email: "staff@example.com" },
         headers: { "Accept" => "application/json" }

    assert_response :ok
    assert session.key?(Webauthn::ChallengeStore::SESSION_KEY)

    second_nonce = SecureRandom.urlsafe_base64(32)
    second_transaction = issue_authorization_request
    second_handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction: second_transaction, base_browser_nonce: second_nonce, base_token: nil,
    )
    second_binding = OperatorAuthAdmissionBinding.find_by!(entry_ref: second_handoff.reference)

    get "/ceremony_bindings", params: { entry_ref: second_handoff.reference }, headers: NAVIGATION

    assert_response :see_other
    second_binding.reload.confirm_base!(
      base_token: nil,
      browser_digest: AuthAdmissionBinding.browser_digest(
        surface: "org", entry_ref: second_binding.entry_ref, nonce: second_nonce,
      ),
    )

    get "/ceremony_bindings", params: { entry_ref: second_handoff.reference }, headers: NAVIGATION

    assert_response :see_other
    assert_equal second_binding.entry_ref, session[BaseFapiAuthAdmission::SESSION_KEY]
    assert_not session.key?(Webauthn::ChallengeStore::SESSION_KEY)
  end

  private

  def assert_finalized_operator_result(result_url, transaction, binding)
    query = URI.decode_www_form(result_url.query).to_h
    result_payload = BaseAuthAdmissionCoordinator.consume_result_reference!(
      reference: query.fetch("result_ref"), surface: "org",
      transaction_ref: transaction.transaction_id, expected_intent: transaction.intent,
    )
    finalization =
      SecurityJwtAuthAccessTokenCodec.stub(:encode, "signed-org-browser-token") do
        Visa::App::OidcAuthorizationResultFinalizer.call!(
          transaction:, binding: binding.reload, result_payload:, current_root: nil,
        )
      end

    assert_instance_of OperatorToken, finalization.root_token
    assert_equal 1, finalization.root_token.authentication_epoch
    assert_equal "2" * 16, finalization.root_token.subject_public_id
    assert_predicate transaction.reload, :base_finalized?
    code = OperatorOidcAuthorizationCode.find_by!(transaction_id: transaction.id)

    assert_equal Digest::SHA256.digest(finalization.authorization_code), code.code_digest
  end

  def issue_authorization_request
    client = OidcClientRegistry.find!("base-org-ww")
    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "org", intent: "sign_in", params: {
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("operator").first,
        response_type: "code",
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: SecureRandom.urlsafe_base64(32),
        code_challenge_method: "S256",
      },
    ).transaction
    OperatorOidcParContext.create!(
      transaction_id: transaction.id, issuer: OidcIssuer.for_resource_type("operator"), realm: "org",
      dpop_jkt: SecureRandom.urlsafe_base64(32), prompt: "omitted", max_age: -1,
      browser_digest: SecureRandom.random_bytes(32),
    )
    transaction
  end
end
