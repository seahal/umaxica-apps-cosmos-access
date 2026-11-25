# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationSignedAnswersTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationAnswersController

  test "only a bound email completion returns to sign in without authentication evidence" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
    auth_session, = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: SecureRandom.uuid,
    )
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    ceremony = SecureRandom.urlsafe_base64(32)
    registration = PublicId.generate
    session[session_key] = {
      "phase" => "awaiting_h2", "sid_digest" => auth_session.sid_digest, "ceremony" => ceremony,
    }
    key = OpenSSL::PKey::RSA.generate(2048)
    jwks = Object.new
    jwks.define_singleton_method(:public_key_for) { |kid:| key.public_key if kid == "fixture-signing-key" }

    @controller.stub(:bound_auth_session, auth_session) do
      BaseRelyingPartyJwksClient.stub(:new, jwks) do
        completion = {
          rto: "start", rsn: "completed", sub: registration, act: registration, rcp: PublicId.generate, mth: "email",
        }
        invalid_answers = [
          sign_answer(key, ceremony: SecureRandom.urlsafe_base64(32), registration:, **completion),
          sign_answer(key, ceremony:, registration:, **completion, aep: 0),
          sign_answer(key, ceremony:, registration:, **completion.merge(rto: "credential")),
        ]
        invalid_answers.each do |answer|
          get :show, params: { h: answer }

          assert_response :bad_request
          assert_equal "awaiting_h2", session.fetch(session_key).fetch("phase")
          assert_not auth_session.reload.authentication_evidence_recorded?
        end

        h2 = sign_answer(key, ceremony:, registration:, **completion)
        get :show, params: { h: h2 }

        assert_response :see_other
        assert_redirected_to auth_app_sign_in_path
        assert_nil session[session_key]
        assert_not auth_session.reload.authentication_evidence_recorded?

        get :show, params: { h: h2 }

        assert_response :bad_request
      end
    end
  end

  private

  def sign_answer(key, ceremony:, registration:, **claims)
    now = Time.current.to_i
    fields = {
      iss: JumpRtSurface.return_origin("BASE_APP"),
      aud: JumpRtSurface.issuer_origin("AUTH_APP"),
      iat: now,
      exp: now + 120,
      jti: SecureRandom.uuid,
      cer: ceremony,
      reg: registration,
    }.merge(claims)
    JWT.encode(fields, key, "PS256", { typ: "registration-answer+jwt", kid: "fixture-signing-key" })
  end
end
