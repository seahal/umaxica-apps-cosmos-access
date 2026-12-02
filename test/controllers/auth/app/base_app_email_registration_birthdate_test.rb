# frozen_string_literal: true

require "test_helper"

class BaseAppEmailRegistrationBirthdateTest < ActionController::TestCase
  tests Auth::App::BaseAppEmailRegistrationPasskeysController

  test "confirmed email and birthdate produce signed encrypted H1 on the historical Base path" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    binding, auth_session, _parent, raw_sid = AuthAdmissionTestFactory.admit!(intent: "sign_up")
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = raw_sid
    nonce = SecureRandom.urlsafe_base64(32)
    session[AuthAppSignFlowBinding::LOCATOR_KEY] = nonce
    flow = binding.sign_up_flows.create!(
      entry_method: "email", step: "start", nonce_digest: Digest::SHA256.hexdigest(nonce),
      expires_at: binding.curfew_at,
    )
    flow.advance_sign_up_to_contact!
    flow.verify_sign_up_contact!
    fb = SignFlowBindingCodec.encode(flow)
    session_key = BaseAppEmailRegistrationSession::SESSION_KEY
    session[session_key] = {
      "phase" => "email_verified",
      "sid_digest" => auth_session.sid_digest,
      "email" => "signup@example.test",
      "proved_at" => Time.current.to_i,
    }
    recipient = OpenSSL::PKey::RSA.generate(2048)
    signer = OpenSSL::PKey::RSA.generate(2048)
    gateway = "https://jump.example.test/"
    redirect = RedirectsTargetResult.ok(kind: :external, source: :test, value: gateway)
    h1_target = nil
    capture_target =
      lambda do |url:, **|
        h1_target = URI.parse(url)
        "fixture-ticket"
      end

    BaseAppH3DevelopmentKeys.stub(:h1_recipient_public_key, recipient.public_key) do
      JitSecurityJwtKeyring.stub(:active_kid, "fixture-signing-key") do
        JitSecurityJwtKeyring.stub(:private_key_for, signer) do
          JumpRtIssuer.stub(:call, capture_target) do
            RedirectsJumpGatewayUrl.stub(:call, redirect) do
              @request.query_string = { fb: }.to_query
              patch :update, params: { birthdate: "1990-01-01" }
            end
          end
        end
      end
    end

    assert_response :see_other
    assert_redirected_to gateway
    state = session.fetch(session_key)
    ceremony = state.fetch("ceremony")

    assert_equal "awaiting_h2", state.fetch("phase")
    assert_not state.key?("email")
    assert_equal "/ceremony/#{ceremony.byteslice(0, 22)}/confirmation", h1_target.path
    assert_equal JumpRtSurface.return_origin("BASE_APP"), h1_target.origin
    assert_signed_h1(h1_target, signer.public_key, recipient, ceremony:)
  end

  private

  def assert_signed_h1(target, signer, recipient, ceremony:)
    fields = URI.decode_www_form(target.query).to_h

    assert_equal %w(h s), fields.keys.sort

    envelope = fields.fetch("h")
    header, detached, signature = fields.fetch("s").split(".")
    input = "#{header}.#{Base64.urlsafe_encode64(envelope, padding: false)}"

    assert_empty detached
    assert signer.verify_pss(
      "SHA256", Base64.urlsafe_decode64(signature), input, salt_length: :digest, mgf1_hash: "SHA256",
    )

    protected_header, key, nonce, ciphertext, tag = envelope.split(".")
    cipher = OpenSSL::Cipher.new("aes-256-gcm").decrypt
    cipher.key = recipient.decrypt(Base64.urlsafe_decode64(key), BaseAppH3Envelope::OAEP)
    cipher.iv = Base64.urlsafe_decode64(nonce)
    cipher.auth_tag = Base64.urlsafe_decode64(tag)
    cipher.auth_data = protected_header
    claims = JSON.parse(cipher.update(Base64.urlsafe_decode64(ciphertext)) + cipher.final)

    assert_equal "signup@example.test", claims.fetch("idf")
    assert_equal "1990-01-01", claims.fetch("bdt")
    assert_equal ceremony, claims.fetch("cer")
  end
end
