# frozen_string_literal: true

require "test_helper"

class Visa::App::Sign::In::ResolutionsControllerTest < ActionDispatch::IntegrationTest
  Finalizer = VisaAppOidcAuthorizationResultFinalizer
  TRANSACTION = "a" * 21

  setup do
    host! ENV.fetch("PUBLIC_VISA_SERVICE_URL")
    https!
  end

  test "rejects speculative and duplicate navigation" do
    get "#{visa_app_sign_in_resolution_path}?transaction_ref=#{TRANSACTION}&transaction_ref=#{TRANSACTION}",
        headers: navigation_headers

    assert_response :bad_request
    assert_equal "private, no-store", response.headers.fetch("Cache-Control")

    get visa_app_sign_in_resolution_path(transaction_ref: TRANSACTION),
        headers: navigation_headers.merge("Sec-Purpose" => "prefetch")

    assert_response :bad_request
  end

  test "requires an admitted browser before showing session choices" do
    with_pending_transaction do |authorization|
      validate =
        lambda do |transaction:, base_browser_nonce:, **|
          assert_equal TRANSACTION, transaction.transaction_id
          assert_nil base_browser_nonce
          raise BaseAuthAdmissionCoordinator::Denied.new("missing binding", code: "session_binding_mismatch")
        end
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, validate) do
        get visa_app_sign_in_resolution_path(transaction_ref: authorization.transaction_id), headers: navigation_headers
      end

      assert_response :bad_request
      assert_not_includes response.body, authorization.transaction_id
    end
  end

  test "expired resolution does not render a form or preview session choices" do
    with_pending_transaction do |authorization|
      expired = ->(**) { raise BaseAuthAdmissionCoordinator::Denied.new("expired", code: "expired_admission") }
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, expired) do
        Finalizer.stub(:preview!, ->(**) { flunk("expired resolution reached preview") }) do
          get visa_app_sign_in_resolution_path(transaction_ref: authorization.transaction_id),
              headers: navigation_headers
        end
      end

      assert_response :bad_request
      assert_select "form", count: 0
    end
  end

  test "expired resolution refuses at and after the owning database curfew with real admission records" do
    [0, 1].each do |offset|
      binding, ceremony, authorization, = AuthAdmissionTestFactory.admit!
      subject = PublicId.generate
      ceremony.record_authentication_evidence!(
        method: "passkey", subject_ref: subject, authentication_epoch: 1,
      )
      authorization.register_authentication!(
        actor_ref: subject, session_ref: ceremony.sid_digest, auth_method: "webauthn", acr: "aal2",
        authentication_event_at: ceremony.authentication_event_at,
      )
      ceremony.complete!
      deadline = binding.curfew_at
      authorization.update!(
        expires_at: deadline + 1.minute, login_challenge_expires_at: deadline + 1.minute,
        result_generation: 1,
      )
      resolution = ClientOidcSessionResolution.create!(
        transaction_id: authorization.id, admission_binding_id: binding.id, subject_public_id: subject,
        result_generation: 1, status: "pending", expires_at: deadline + 1.minute,
      )

      authorization.class.stub(:database_now, deadline + offset.seconds) do
        BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, binding) do
          get visa_app_sign_in_resolution_path(transaction_ref: authorization.transaction_id),
              headers: navigation_headers
        end
      end

      assert_response :bad_request
      assert_select "form", count: 0
      assert_equal "private, no-store", response.headers.fetch("Cache-Control")
      assert_predicate authorization.reload, :authenticated?
      assert_predicate binding.reload, :redeemed?
      assert_predicate ceremony.reload, :completed?
      assert_equal "pending", resolution.reload.status
    end
  end

  test "renders browser-bound choices with only a nonce-bound history check" do
    choice = Struct.new(:public_id, :created_at, :last_used_at).new("b" * 21, Time.current, Time.current)
    alternative = Struct.new(:public_id, :created_at, :last_used_at).new("c" * 21, Time.current, nil)
    pending = Finalizer::PendingResolution.new(sessions: [choice, alternative], selections_required: 1)

    key = OpenSSL::PKey::RSA.generate(3072)
    now = Time.current.to_i
    kid = "governance-test-kid"
    claims = {
      v: 1,
      realm: "app",
      iss: "https://www.umaxica.app",
      aud: "urn:umaxica:display-snapshot-reader:app",
      iat: now,
      exp: now + 300,
      display: { language: "en", theme: "dark" },
    }
    cookies["__Secure-display-snapshot"] =
      JWT.encode(claims, key, "PS256", { typ: "umaxica-display-snapshot+jwt", kid: })

    with_pending_transaction do |authorization|
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Struct.new(:id).new(1)) do
        Finalizer.stub(:preview!, pending) do
          stubs =
            Faraday::Adapter::Test::Stubs.new do |http|
              http.get("https://www.umaxica.app/.well-known/jwks.json") do
                [200, {}, { keys: [JitSecurityJwtJwk.export_public(key, kid:)] }.to_json]
              end
            end

          stub_outbound_http(stubs) do
            assert_no_queries_match(/preference|experience/i) do
              get visa_app_sign_in_resolution_path(transaction_ref: authorization.transaction_id),
                  headers: navigation_headers
            end
          end
        end
      end
    end

    assert_response :success
    assert_select "html[lang=en][data-theme=dark]", count: 1
    policy = response.headers.fetch("Content-Security-Policy")
    script = response.parsed_body.at_css("script[data-endpoint]")
    nonce = script["nonce"]

    assert_equal I18n.t("visa.app.sign.in.resolution.invalid", locale: :en), script["data-refusal"]
    assert_includes policy, "script-src 'nonce-#{nonce}'"
    callback = URI(OidcClientRegistry.find!("base-app-ww").redirect_uris_by_realm.fetch("client").first)
    callback.query = nil

    assert_equal "form-action 'self' #{callback}", policy.split("; ").find { |part| part.start_with?("form-action ") }
    assert_equal "same-origin", response.headers.fetch("Referrer-Policy")
    assert_select "input[type=radio][name='sessions[]'][required]", 2
    assert_select "input[type=checkbox][name='sessions[]']", 0
    assert_select "form[data-turbo]", 0
    assert_select "form input[name='_method'][value='delete']", 1
    assert_select ".auth-app-submit > input[type=submit]", 1
    assert_select ".auth-app-cancel > button[popovertarget=auth-app-cancel-confirm]", 1
    assert_select "script", 1
    assert_not_includes response.body, choice.public_id
  end

  test "history HEAD checks the pending selection without previewing or consuming it" do
    stamp = "b" * 64
    headers = {
      "Sec-Fetch-Site" => "same-origin",
      "X-Cosmos-Ceremony-History" => stamp,
      "X-Cosmos-Ceremony-Reference" => TRANSACTION,
    }
    [stamp, nil].each do |pending_stamp|
      with_pending_transaction do
        BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Struct.new(:id).new(1)) do
          BrowserCeremonyHistoryValue.stub(:visa, pending_stamp) do
            Finalizer.stub(:preview!, ->(**) { flunk("history HEAD entered the resolution flow") }) do
              head visa_app_sign_in_resolution_path, headers: headers
            end
          end
        end
      end

      assert_response pending_stamp ? :no_content : :gone
      assert_nil response.headers["Set-Cookie"]
      assert_nil response.location
    end
  end

  test "renders checkboxes when more than one session must end" do
    choices =
      %w(b c).map do |letter|
        Struct.new(:public_id, :created_at, :last_used_at).new(letter * 21, Time.current, nil)
      end
    pending = Finalizer::PendingResolution.new(sessions: choices, selections_required: 2)

    with_pending_transaction do |authorization|
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Struct.new(:id).new(1)) do
        Finalizer.stub(:preview!, pending) do
          get visa_app_sign_in_resolution_path(transaction_ref: authorization.transaction_id),
              headers: navigation_headers
        end
      end
    end

    assert_response :success
    assert_select "input[type=checkbox][name='sessions[]']", 2
    assert_select "input[type=radio][name='sessions[]']", 0
  end

  test "lists session choices oldest first when the finalizer returns them newest first" do
    now = Time.current
    newest = Struct.new(:public_id, :created_at, :last_used_at).new("b" * 21, now, nil)
    oldest = Struct.new(:public_id, :created_at, :last_used_at).new("c" * 21, now - 2.days, nil)
    middle = Struct.new(:public_id, :created_at, :last_used_at).new("d" * 21, now - 1.day, nil)
    pending = Finalizer::PendingResolution.new(sessions: [newest, middle, oldest], selections_required: 1)

    with_pending_transaction do |authorization|
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Struct.new(:id).new(1)) do
        Finalizer.stub(:preview!, pending) do
          get visa_app_sign_in_resolution_path(transaction_ref: authorization.transaction_id),
              headers: navigation_headers
        end
      end
    end

    assert_response :success
    expected =
      [oldest, middle, newest].map do |session|
        Digest::SHA256.hexdigest("#{TRANSACTION}:#{session.public_id}")
      end

    assert_equal expected, css_select("input[name='sessions[]']").pluck("value")
  end

  test "rejects unfamiliar selection references before requesting termination" do
    choice = Struct.new(:public_id, :created_at, :last_used_at).new("b" * 21, Time.current, nil)
    pending = Finalizer::PendingResolution.new(sessions: [choice], selections_required: 1)

    with_pending_transaction do |authorization|
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Struct.new(:id).new(1)) do
        Finalizer.stub(:preview!, pending) do
          Finalizer.stub(:continue!, ->(**) { flunk("unfamiliar choice reached termination") }) do
            post visa_app_sign_in_resolution_path, params: {
              transaction_ref: authorization.transaction_id, sessions: ["e" * 64],
            }
          end
        end
      end
    end

    assert_response :unprocessable_content
    assert_select "[role=alert]", 1
  end

  test "completed session selection offers a new DBSC registration challenge" do
    device = ClientDeviceSession.create!(subject_public_id: "dbsc-resolution-subject")
    root = ClientToken.create!(
      subject_public_id: device.subject_public_id, device_session: device,
      authentication_epoch: 0,
    )
    finalized = Finalizer::Result.new(
      root_token: root, access_token: "test-access", access_expires_at: 1.minute.from_now,
      refresh_token: root.rotate_refresh_token!, authorization_code: "test-code", code_expires_at: 1.minute.from_now,
    )
    choice = Struct.new(:public_id, :created_at).new("b" * 21, Time.current)
    pending = Finalizer::PendingResolution.new(sessions: [choice], selections_required: 1)
    selection = Digest::SHA256.hexdigest("#{TRANSACTION}:#{choice.public_id}")
    get visa_app_sign_in_resolution_path, headers: navigation_headers
    session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY] = SecureRandom.urlsafe_base64(32)
    session[:preexisting_visa_authentication_state] = "pre-sign-in"

    with_pending_transaction do |authorization|
      BaseAuthAdmissionCoordinator.stub(:validate_result_browser_binding!, Struct.new(:id).new(1)) do
        Finalizer.stub(:preview!, pending) do
          Finalizer.stub(:continue!, finalized) do
            post visa_app_sign_in_resolution_path, params: {
              transaction_ref: authorization.transaction_id, sessions: [selection],
            }
          end
        end
      end
    end

    assert_response :see_other
    challenge = root.dbsc_challenges.find_by!(purpose: "registration")

    registration = response.headers.fetch("Secure-Session-Registration")
    value = registration[/challenge="([^"]+)"/, 1]

    assert_equal challenge.challenge, OpenSSL::Digest::SHA256.hexdigest(value)
    assert_equal DbscHeaderSerializer.registration(path: "/dbsc/session", challenge: value), registration
    assert response.cookies.key?(AuthenticationCookieName.refresh)
    assert_nil session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY]
    assert_nil session[:preexisting_visa_authentication_state]
  end

  private

  def navigation_headers
    { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
  end

  def with_pending_transaction
    client = OidcClientRegistry.find!("base-app-ww")
    transaction = ClientOidcAuthorizationTransaction.new(
      transaction_id: TRANSACTION, client_id: client.client_id, response_type: "code", scope: "openid",
      redirect_uri: client.redirect_uris_by_realm.fetch("client").first,
      login_challenge_expires_at: 5.minutes.from_now, expires_at: 5.minutes.from_now,
    )
    transaction.par_context = ClientOidcParContext.new(issuer: OidcIssuer.for_resource_type("client"), realm: "app")
    relation = Minitest::Mock.new
    relation.expect(:find_by, transaction, [], transaction_id: TRANSACTION, surface: "app")
    transaction.stub(:authenticated?, true) do
      ClientOidcAuthorizationTransaction.stub(:includes, relation) { yield(transaction) }
    end
    relation.verify
  end
end
