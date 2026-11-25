# frozen_string_literal: true

require "test_helper"

class AuthOidcHandoffSessionResetTest < ActionDispatch::IntegrationTest
  self.fixture_table_names = []

  [
    ["app", "client", "base-app-ww", "PUBLIC_AUTH_SERVICE_URL",
     ClientAuthAdmissionBinding, ClientAuthCeremonySession, :auth_app_sign_oidc_handoff_path,],
    ["org", "operator", "base-org-ww", "PUBLIC_AUTH_STAFF_URL",
     OperatorAuthAdmissionBinding, OperatorAuthCeremonySession, :auth_org_sign_oidc_handoff_path,],
  ].each do |surface, resource_type, client_id, host_key, binding_model, session_model, route|
    test "Auth #{surface} OIDC handoff clears pre-sign-in state and rejects replay" do
      host! ENV.fetch(host_key)
      https!
      client = OidcClientRegistry.find!(client_id)
      parent = OidcAuthorizationTransactionCoordinator.issue!(
        surface:, intent: "authentication", params: {
          client_id: client.client_id,
          redirect_uri: client.redirect_uris_by_realm.fetch(resource_type).first,
          response_type: "code",
          scope: "openid",
          state: SecureRandom.urlsafe_base64(32),
          nonce: SecureRandom.urlsafe_base64(32),
          code_challenge: SecureRandom.urlsafe_base64(32),
          code_challenge_method: "S256",
        },
      ).transaction
      base_browser_nonce = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
      handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
        transaction: parent, base_browser_nonce:, base_token: nil,
      )
      binding = binding_model.find_by!(entry_ref: handoff.reference)
      attached_session, = session_model.issue!
      auth_session, auth_sid = session_model.rotate_and_admit!(
        admission_purpose: "authentication_handoff",
        authorization_transaction_ref: parent.transaction_id,
      )
      binding.attach_auth_session!(auth_session: attached_session, confirmation_ref: SecureRandom.uuid)
      binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
      binding.redeem!(auth_session: attached_session, admitted_auth_session: auth_session)
      subject_ref = (surface == "app") ? "a" * 21 : "0123456789ABCDEF"
      if surface == "app"
        auth_session.record_authentication_evidence!(method: "passkey", subject_ref:)
      else
        auth_session.record_authentication_evidence!(method: "passkey")
      end
      if surface == "org"
        OperatorAuthCeremonyPasskeyEvidence.create!(
          operator_auth_ceremony_session: auth_session, subject_ref:, authentication_epoch: 0,
        )
      end
      result_ref = SecureRandom.uuid
      issuance = BaseAuthAdmissionCoordinator::Issuance.new(
        transaction: parent, code: "unused-result-code", reference: result_ref,
      )
      session[BaseFapiAuthAdmission::SESSION_KEY] = handoff.reference
      session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY] = handoff.reference
      session[Webauthn::ChallengeStore::SESSION_KEY] = {
        "step-up-challenge" => { "challenge" => "old-challenge", "expires_at" => 1.minute.from_now.to_i },
      }
      session["omniauth.state"] = "old-omniauth-state"
      session["omniauth.origin"] = "https://provider.example"
      session[Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY] = { "otp_ref" => "old-sign-in-state" }
      session["base_app_google_registration_oauth"] = { "intent" => "signup" }
      session[BaseAppEmailRegistrationSession::SESSION_KEY] = { "phase" => "email_verified" }
      auth_sid_cookie = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
      cookies[auth_sid_cookie] = auth_sid

      BaseAuthAdmissionCoordinator.stub(:register_result_and_issue!, issuance) do
        get public_send(route),
            headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
      end

      assert_response :see_other
      assert_equal "/oidc/result", URI(response.location).path
      assert_equal AuthCeremonySession::STATUS_COMPLETED, auth_session.reload.status_id
      assert_predicate cookies[auth_sid_cookie], :blank?
      assert_nil session[BaseFapiAuthAdmission::SESSION_KEY]
      assert_nil session[BaseFapiAuthAdmission::REGISTRATION_SIGN_IN_KEY]
      assert_nil session[Webauthn::ChallengeStore::SESSION_KEY]
      assert_nil session["omniauth.state"]
      assert_nil session["omniauth.origin"]
      assert_nil session[Auth::App::BaseAppEmailSignInsController::SIGN_IN_KEY]
      assert_nil session["base_app_google_registration_oauth"]
      assert_nil session[BaseAppEmailRegistrationSession::SESSION_KEY]

      get public_send(route),
          headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      assert_response :bad_request
    end
  end
end
