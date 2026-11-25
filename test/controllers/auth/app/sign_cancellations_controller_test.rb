# frozen_string_literal: true

require "test_helper"

class Auth::App::SignCancellationsControllerTest < ActionController::TestCase
  tests Auth::App::Sign::CancellationsController

  test "cancels the Auth ceremony before requesting release of the pending telephone registration" do
    _parent, _binding, ceremony = admit_browser
    key = BaseAppEmailRegistrationSession::SESSION_KEY
    registration = PublicId.generate
    reference = SecureRandom.urlsafe_base64(32)
    session[key] = {
      "phase" => "telephone_passkey",
      "sid_digest" => ceremony.sid_digest,
      "registration_id" => registration,
      "ceremony" => reference,
    }
    calls = []
    api = Object.new
    api.define_singleton_method(:call) do |operation:, attributes:|
      calls << [ceremony.reload.cancelled?, operation, attributes]
      ClientAuthApiClient::Result.new(status: :unavailable, claims: nil, reason: "fixture_timeout")
    end

    ClientAuthApiClient.stub(:new, -> { api }) do
      post :create, params: AppSignInPageBindingValue.parameters(session)
    end

    assert_response :see_other
    assert_equal visa_app_oidc_cancellation_path, URI(response.location).path
    assert_nil session[key]
    assert_equal [
      [true, "registration_cancellation", {
        reg: registration, sub: registration, mth: "telephone", cer: reference, browser_digest: ceremony.sid_digest,
      },],
    ], calls
  end

  test "records a closed page refusal without including the page marker" do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    marker = SecureRandom.urlsafe_base64(32)
    events = []
    Rails.logger.stub(:info, ->(message = nil, &) { events << message }) do
      post :create, params: { ceremony: marker }
    end

    assert_response :gone
    assert_includes events, JitLogEvent.format(
      "auth.sign_entry_exit.refused", controller: "auth/app/sign/cancellations", reason: :page_binding_mismatch,
    )
    assert_not_includes events.join, marker
  end

  test "a concurrent cancellation returns the committed redirect without setting cookies again" do
    parent, _binding, ceremony = admit_browser
    prepare = BaseAuthAdmissionCoordinator.method(:prepare_cancellation!)
    winner = nil
    race =
      lambda do |**arguments|
        losing_preparation = prepare.call(**arguments)
        winning_preparation = prepare.call(**arguments)
        winner = BaseAuthAdmissionCoordinator.commit_cancellation!(
          transaction: parent,
          preparation: winning_preparation,
        )
        ceremony.cancel!
        losing_preparation
      end
    marker = AppSignInPageBindingValue.parameters(session)
    BaseAuthAdmissionCoordinator.stub(:prepare_cancellation!, race) { post :create, params: marker }

    assert_response :see_other
    assert_empty response.cookies
    assert_equal winner.reference, URI.decode_www_form(URI(response.location).query).to_h.fetch("cancellation_ref")

    original_location = response.location
    post :create, params: marker

    assert_redirected_to original_location
    assert_empty response.cookies

    ClientOidcAuthorizationTransaction.stub(:database_now, parent.reload.canceled_at + 10.seconds) do
      post :create, params: marker
    end

    assert_response :bad_request
    assert_nil response.location
  end

  test "another ceremony cookie cannot replay a committed cancellation" do
    _parent, binding, _ceremony = admit_browser
    marker = AppSignInPageBindingValue.parameters(session)
    post :create, params: marker

    assert_response :see_other

    _other, unrelated_sid = ClientAuthCeremonySession.issue!
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = unrelated_sid
    post :create, params: marker

    assert_response :bad_request
    assert_nil response.location
  end

  test "a cancel prepared before a switch cannot cancel the newer ceremony or its parent" do
    parent, binding, ceremony = admit_browser
    prepare = BaseAuthAdmissionCoordinator.method(:prepare_cancellation!)
    race =
      lambda do |**arguments|
        preparation = prepare.call(**arguments)
        parent.with_lock do
          binding.lock!
          ceremony.cancel!
          binding.switch!(auth_session: ceremony)
        end
        preparation
      end

    BaseAuthAdmissionCoordinator.stub(:prepare_cancellation!, race) do
      post :create, params: AppSignInPageBindingValue.parameters(session)
    end

    assert_response :bad_request
    assert_predicate parent.reload, :pending?
    assert_predicate binding.reload, :switched?
  end

  test "a new cancellation commits immediately before the curfew" do
    parent, binding, ceremony = admit_browser
    observed_at = binding.curfew_at - 1.second
    marker = AppSignInPageBindingValue.parameters(session)

    binding.class.stub(:database_now, observed_at) do
      ceremony.class.stub(:database_now, observed_at) do
        parent.class.stub(:database_now, observed_at) do
          post :create, params: marker
        end
      end
    end

    assert_response :see_other
    assert_predicate parent.reload, :canceled?
    assert_predicate ceremony.reload, :cancelled?
  end

  test "a new cancellation refuses exactly at and immediately after the curfew" do
    [0, 1].each do |offset|
      parent, binding, ceremony = admit_browser
      deadline = binding.curfew_at
      observed_at = deadline + offset.seconds
      marker = AppSignInPageBindingValue.parameters(session)
      @request.cookies.delete(JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid")
      events = []

      binding.class.stub(:database_now, observed_at) do
        ceremony.class.stub(:database_now, observed_at) do
          parent.class.stub(:database_now, observed_at) do
            Rails.logger.stub(:info, ->(message = nil, &) { events << message }) do
              post :create, params: marker
            end
          end
        end
      end

      assert_includes events, JitLogEvent.format(
        "auth.sign_entry_exit.refused", controller: "auth/app/sign/cancellations", reason: :expired_admission,
      )
      assert_response :gone
      assert_equal I18n.t("sign.app.authentication.sign_in_expired"), response.body
      assert_equal "private, no-store", response.headers.fetch("Cache-Control")
      assert_equal "no-referrer", response.headers.fetch("Referrer-Policy")
      assert_predicate parent.reload, :pending?
      assert_predicate ceremony.reload, :admitted?
      assert_nil parent.reload.cancellation_handoff_ref
      assert_nil response.location
    end
  end

  private

  def admit_browser
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    client = OidcClientRegistry.find!("base-app-ww")
    parent = OidcAuthorizationTransactionCoordinator.issue!(
      surface: "app", intent: "authentication", params: {
        client_id: client.client_id,
        redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
        response_type: "code",
        scope: "openid",
        state: SecureRandom.urlsafe_base64(32),
        nonce: SecureRandom.urlsafe_base64(32),
        code_challenge: SecureRandom.urlsafe_base64(32),
        code_challenge_method: "S256",
      },
    ).transaction
    handoff = BaseAuthAdmissionCoordinator.issue_handoff!(
      transaction: parent, base_browser_nonce: SecureRandom.urlsafe_base64(32), base_token: nil,
    )
    binding = ClientAuthAdmissionBinding.find_by!(entry_ref: handoff.reference)
    attached, = ClientAuthCeremonySession.issue!
    ceremony, sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: parent.transaction_id,
      expires_at: binding.curfew_at,
    )
    binding.attach_auth_session!(auth_session: attached, confirmation_ref: SecureRandom.uuid)
    binding.confirm_base!(base_token: nil, browser_digest: binding.base_browser_digest)
    binding.redeem!(auth_session: attached, admitted_auth_session: ceremony)
    session[BaseFapiAuthAdmission::SESSION_KEY] = binding.entry_ref
    @request.cookies[JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"] = sid
    [parent, binding, ceremony]
  end
end
