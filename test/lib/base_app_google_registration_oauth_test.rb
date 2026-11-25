# frozen_string_literal: true

require "test_helper"

class BaseAppGoogleRegistrationOauthTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "an admitted registration starts with PKCE, nonce and a durable one-time state" do
    admission, = ClientAuthCeremonySession.issue!(expires_at: 2.minutes.from_now)
    admission.admit!(admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate)
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    app = ->(_env) { [404, {}, []] }
    middleware = BaseAppGoogleRegistrationOauth.new(app, "fixture-client", "fixture-secret")
    env = Rack::MockRequest.env_for("#{issuer}/social/google/registration", method: "POST")
    env["rack.session"] = {}
    previous = OmniAuth.config.request_validation_phase
    OmniAuth.config.request_validation_phase = ->(_env) { }
    redirected_state = nil
    record_state =
      lambda do |state:, provider:, intent:|
        assert_equal "google", provider
        assert_equal "signup", intent
        @issued_state = state
        true
      end

    live_admission = ->(**_arguments, &block) { block.call(nil, admission) }
    BaseAppGoogleRegistrationAdmission.stub(:resolve!, admission) do
      BaseAppGoogleRegistrationAdmission.stub(:with_live_admission!, live_admission) do
        SecurityConsumedJti.stub(:consume!, true) do
          SocialAuthCallbackStateStore.stub(:issue!, record_state) do
            status, headers, = middleware.call(env)

            assert_equal 303, status
            target = URI(headers.fetch("location"))

            assert_equal "accounts.google.com", target.host
            parameters = URI.decode_www_form(target.query).to_h
            redirected_state = parameters.fetch("state")

            assert_equal "#{issuer}/social/google/callback", parameters.fetch("redirect_uri")
            assert_equal "openid", parameters.fetch("scope")
            assert_equal "S256", parameters.fetch("code_challenge_method")
            assert_predicate parameters.fetch("nonce"), :present?
          end
        end
      end
    end

    assert_equal @issued_state, redirected_state
  ensure
    OmniAuth.config.request_validation_phase = previous
  end

  test "provider errors and user cancellation fail locally at the App callback" do
    admission, = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate,
    )
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = BaseAppGoogleRegistrationOauth.new(
      ->(_env) { flunk("failed callbacks must stop in the strategy") }, "fixture-client", "fixture-secret",
    )

    context = BaseAppGoogleRegistrationAdmission.context_for(admission, intent: "login")
    %w(server_error access_denied).each do |error|
      state = SecureRandom.urlsafe_base64(32)
      env = Rack::MockRequest.env_for("#{issuer}/social/google/callback?error=#{error}&state=#{state}")
      env["rack.session.options"] = {}
      env["rack.session"] = {
        "omniauth.state" => state,
        "base_app_google_registration_oauth_state" => state,
        "base_app_google_registration_oauth" => context,
      }

      live_admission = ->(**_arguments, &block) { block.call(nil, admission) }
      BaseAppGoogleRegistrationAdmission.stub(:resolve!, admission) do
        BaseAppGoogleRegistrationAdmission.stub(:with_live_admission!, live_admission) do
          SocialAuthCallbackStateStore.stub(:consume!, true) do
            status, headers, = middleware.call(env)

            assert_equal 400, status
            assert_match(%r{\Atext/plain}, headers.fetch("content-type"))
            assert_equal "no-store", headers.fetch("cache-control")
            assert_nil headers["location"]
            assert env.fetch("rack.session.options")[:skip]
          end
        end
      end
    end
  end

  %w(google apple).each do |provider|
    test "a replayed #{provider} callback and stale start leave a newer tab's state intact" do
      admission, = ClientAuthCeremonySession.rotate_and_admit!(
        admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate,
      )
      issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
      app = ->(_env) { flunk("the stale request must never reach the callback application") }
      middleware =
        if provider == "google"
          BaseAppGoogleRegistrationOauth.new(app, "fixture-client", "fixture-secret")
        else
          pem = OpenSSL::PKey::EC.generate("prime256v1").to_pem
          BaseAppAppleRegistrationOauth.new(app, "fixture-client", "fixture-team", "fixture-key", pem)
        end
      context_key = "base_app_#{provider}_registration_oauth"
      state = SecureRandom.urlsafe_base64(32)
      session = {
        BaseFapiAuthAdmission::SESSION_KEY => SecureRandom.urlsafe_base64(32),
        context_key => BaseAppGoogleRegistrationAdmission.context_for(admission, intent: "login"),
        "#{context_key}_state" => state,
        "omniauth.state" => state,
        "omniauth.nonce" => "newer-tab",
      }
      browser_state = session.deep_dup
      old_query = URI.encode_www_form(state: SecureRandom.urlsafe_base64(32))
      stale_requests = [
        Rack::MockRequest.env_for("#{issuer}/social/#{provider}/callback?#{old_query}"),
        Rack::MockRequest.env_for("#{issuer}/social/#{provider}/session?ceremony=stale", method: "POST"),
      ]
      previous = OmniAuth.config.request_validation_phase
      OmniAuth.config.request_validation_phase = ->(_env) { }

      BaseAppGoogleRegistrationAdmission.stub(
        :resolve!, ->(**) {
                     flunk("stale requests must not resolve admission")
                   },
      ) do
        SocialAuthCallbackStateStore.stub(:consume!, ->(**) { flunk("stale requests must not consume state") }) do
          stale_requests.each do |env|
            env["rack.session"] = session
            env["rack.session.options"] = {}
            status, headers, body = middleware.call(env)

            assert_equal 410, status
            assert_equal "private, no-store", headers.fetch("cache-control")
            assert_equal "text/plain; charset=utf-8", headers.fetch("content-type")
            assert_equal I18n.t("sign.app.authentication.operation_unavailable"), body.join
            assert_nil headers["location"]
            assert env.fetch("rack.session.options")[:skip]
            assert_equal browser_state, session.slice(*browser_state.keys)
          end
        end
      end

      assert_predicate admission.reload, :admitted?
    ensure
      OmniAuth.config.request_validation_phase = previous
    end
  end

  test "a disabled provider or sign-in switch stops new OAuth requests before issuing state" do
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = BaseAppGoogleRegistrationOauth.new(->(_env) { [404, {}, []] }, "fixture-client", "fixture-secret")
    previous = OmniAuth.config.request_validation_phase
    OmniAuth.config.request_validation_phase = ->(_env) { }
    %i(social_ceremony_app_google sign_in_available_app).each do |flag|
      Flipper.disable(flag)
      env = Rack::MockRequest.env_for("#{issuer}/social/google/session", method: "POST")
      env["rack.session"] = {}

      BaseAppGoogleRegistrationAdmission.stub(:resolve!, ->(**) { flunk("OAuth admission must not be reached") }) do
        status, headers, = middleware.call(env)

        assert_equal 503, status
        assert_equal "no-store", headers.fetch("cache-control")
      end
      Flipper.enable(flag)
    end
  ensure
    OmniAuth.config.request_validation_phase = previous
  end

  test "callback state consumption uses the database curfew boundary" do
    [-1, 0, 1].each do |offset|
      binding, ceremony, _transaction, = AuthAdmissionTestFactory.admit!
      state = SecureRandom.urlsafe_base64(32)
      decision_time = binding.curfew_at + offset.seconds

      assert ClientOauthCallbackState.issue!(
        state:, provider: "google", intent: "signup", now: decision_time - 1.minute,
      )

      binding.class.stub(:database_now, decision_time) do
        if offset.negative?
          assert BaseAppGoogleRegistrationAdmission.consume_callback_state!(
            admitted: ceremony, entry_ref: binding.entry_ref, state:, provider: "google", intent: "signup",
          )
        else
          error =
            assert_raises(BaseAuthAdmissionCoordinator::Denied) do
              BaseAppGoogleRegistrationAdmission.consume_callback_state!(
                admitted: ceremony, entry_ref: binding.entry_ref, state:, provider: "google", intent: "signup",
              )
            end
          assert_equal "expired_admission", error.code
        end
      end

      callback_state = ClientOauthCallbackState.find_by!(state_digest: ClientOauthCallbackState.digest_state(state))
      if offset.negative?
        assert_predicate callback_state.consumed_at, :present?
      else
        assert_nil callback_state.consumed_at
      end
    end
  end

  test "an expired admission reveals expiry only with its trusted binding and matching browser" do
    binding, ceremony, _transaction, raw_sid = AuthAdmissionTestFactory.admit!
    deadline = binding.curfew_at
    unrelated_sid = ClientAuthCeremonySession.encode_sid(SecureRandom.random_bytes(ClientAuthCeremonySession::SID_BYTES))

    binding.class.stub(:database_now, deadline) do
      [nil, raw_sid].each do |browser_sid|
        error =
          assert_raises(BaseAuthAdmissionCoordinator::Denied) do
            BaseAppGoogleRegistrationAdmission.resolve!(
              entry_ref: binding.entry_ref, raw_sid: browser_sid, intent: "login",
            )
          end
        assert_equal "expired_admission", error.code
      end

      error =
        assert_raises(BaseAuthAdmissionCoordinator::Denied) do
          BaseAppGoogleRegistrationAdmission.resolve!(
            entry_ref: binding.entry_ref, raw_sid: unrelated_sid, intent: "login",
          )
        end
      assert_equal "invalid_admission", error.code
    end

    assert_predicate ceremony, :admitted?
  end

  test "an expired social start with a missing Auth SID returns safe 410 and suppresses session persistence" do
    binding, = AuthAdmissionTestFactory.admit!
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = BaseAppGoogleRegistrationOauth.new(
      ->(_env) { flunk("expired starts must stop in the strategy") }, "fixture-client", "fixture-secret",
    )
    marker = Digest::SHA256.hexdigest(binding.entry_ref)
    session = { BaseFapiAuthAdmission::SESSION_KEY => binding.entry_ref }
    env = Rack::MockRequest.env_for(
      "#{issuer}/social/google/session?ceremony=#{marker}", method: "POST",
    )
    env["rack.session"] = session
    env["rack.session.options"] = {}
    previous = OmniAuth.config.request_validation_phase
    OmniAuth.config.request_validation_phase = ->(_env) { }

    binding.class.stub(:database_now, binding.curfew_at) do
      status, headers, body = middleware.call(env)

      assert_equal 410, status
      assert_equal I18n.t("sign.app.authentication.sign_in_expired"), body.join
      assert_equal "private, no-store", headers.fetch("cache-control")
      assert_equal "no-referrer", headers.fetch("referrer-policy")
      assert_includes headers.fetch("content-security-policy"), "script-src 'none'"
      assert env.fetch("rack.session.options")[:skip]
    end

    assert_equal binding.entry_ref, session.fetch(BaseFapiAuthAdmission::SESSION_KEY)
    assert_not session.key?("base_app_google_registration_oauth")
    assert_not session.key?("base_app_google_registration_oauth_state")
  ensure
    OmniAuth.config.request_validation_phase = previous
  end

  test "starting Google OAuth clears stale Apple and OmniAuth keys from the session" do
    admission, = ClientAuthCeremonySession.issue!(expires_at: 2.minutes.from_now)
    admission.admit!(admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate)
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = BaseAppGoogleRegistrationOauth.new(->(_env) { [404, {}, []] }, "fixture-client", "fixture-secret")
    env = Rack::MockRequest.env_for("#{issuer}/social/google/registration", method: "POST")
    env["rack.session"] = {
      BaseFapiAuthAdmission::SESSION_KEY => "keep-entry-ref",
      "base_app_apple_registration_oauth" => { "intent" => "login", "sid_digest" => "stale" },
      "base_app_apple_registration_oauth_state" => "stale-apple-state",
      "omniauth.origin" => "https://auth.umaxica.app/sign/in",
      "omniauth.params" => { "ceremony" => "stale" },
    }
    previous = OmniAuth.config.request_validation_phase
    OmniAuth.config.request_validation_phase = ->(_env) { }

    live_admission = ->(**_arguments, &block) { block.call(nil, admission) }
    BaseAppGoogleRegistrationAdmission.stub(:resolve!, admission) do
      BaseAppGoogleRegistrationAdmission.stub(:with_live_admission!, live_admission) do
        SecurityConsumedJti.stub(:consume!, true) do
          SocialAuthCallbackStateStore.stub(:issue!, true) do
            status, = middleware.call(env)

            assert_equal 303, status
          end
        end
      end
    end

    assert_equal "keep-entry-ref", env["rack.session"][BaseFapiAuthAdmission::SESSION_KEY]
    assert_not env["rack.session"].key?("base_app_apple_registration_oauth")
    assert_not env["rack.session"].key?("base_app_apple_registration_oauth_state")
    assert_not env["rack.session"].key?("omniauth.origin")
    assert_not env["rack.session"].key?("omniauth.params")
    assert env["rack.session"].key?("base_app_google_registration_oauth")
  ensure
    OmniAuth.config.request_validation_phase = previous
  end

  test "restarting Google OAuth in the same ceremony succeeds and replaces the previous state" do
    admission, = ClientAuthCeremonySession.issue!(expires_at: 2.minutes.from_now)
    admission.admit!(admission_purpose: "authentication_handoff", authorization_transaction_ref: PublicId.generate)
    issuer = Rails.configuration.x.boot_config.fetch(:hosts).auth_service.to_s
    middleware = BaseAppGoogleRegistrationOauth.new(->(_env) { [404, {}, []] }, "fixture-client", "fixture-secret")
    session = { BaseFapiAuthAdmission::SESSION_KEY => SecureRandom.urlsafe_base64(32) }
    query = URI.encode_www_form(AppSignInPageBindingValue.parameters(session))
    previous = OmniAuth.config.request_validation_phase
    OmniAuth.config.request_validation_phase = ->(_env) { }
    live_admission = ->(**_arguments, &block) { block.call(nil, admission) }

    first_state = nil
    second_state = nil
    BaseAppGoogleRegistrationAdmission.stub(:resolve!, admission) do
      BaseAppGoogleRegistrationAdmission.stub(:with_live_admission!, live_admission) do
        SocialAuthCallbackStateStore.stub(:issue!, true) do
          env1 = Rack::MockRequest.env_for("#{issuer}/social/google/session?#{query}", method: "POST")
          env1["rack.session"] = session
          status1, headers1, = middleware.call(env1)

          assert_equal 303, status1
          first_state = URI.decode_www_form(URI(headers1.fetch("location")).query).to_h.fetch("state")

          env2 = Rack::MockRequest.env_for("#{issuer}/social/google/session?#{query}", method: "POST")
          env2["rack.session"] = session
          status2, headers2, = middleware.call(env2)

          assert_equal 303, status2
          second_state = URI.decode_www_form(URI(headers2.fetch("location")).query).to_h.fetch("state")
        end
      end
    end

    assert_not_equal first_state, second_state
    assert_equal second_state, session.fetch("base_app_google_registration_oauth_state")
  ensure
    OmniAuth.config.request_validation_phase = previous
  end
end
