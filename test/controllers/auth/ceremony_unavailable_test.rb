# typed: false
# frozen_string_literal: true

require "test_helper"

class AuthCeremonyUnavailableTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  self.fixture_table_names = []

  test "new ceremonies fail explicitly before reading an account or creating a ceremony" do
    ["PUBLIC_AUTH_SERVICE_URL", "PUBLIC_AUTH_STAFF_URL"].each do |host_key|
      host! ENV.fetch(host_key)
      https!
      paths = %w(/verification /verification/setup/new)
      paths += %w(/sign/in /sign/up) if host_key == "PUBLIC_AUTH_STAFF_URL"
      paths.each do |path|
        get path

        assert_response :service_unavailable
        assert_equal "Service unavailable", response.body
        assert_includes response.headers.fetch("Cache-Control"), "no-store"
        assert_nil response.headers["Location"]
        assert_not response.headers["Set-Cookie"].to_s.match?(/(?:__Host-)?auth_sid=/)
      end
    end
  end

  test "App ceremony actions refuse a browser without an admission even when it has an Auth SID" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    ceremony, raw_sid = ClientAuthCeremonySession.rotate_and_admit!(
      admission_purpose: "authentication_handoff", authorization_transaction_ref: SecureRandom.uuid,
    )
    cookie = JitSessionCookieConfig.force_secure? ? "__Host-auth_sid" : "auth_sid"
    cookies[cookie] = raw_sid
    navigation = { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }
    requests = {
      gone: {
        get: %w(/sign/in/passkey/new /sign/in/email/new /sign/in/email/edit /sign/in/secret/new),
        post: %w(/sign/in/passkey/options /sign/in/passkey/verification /sign/cancellation /sign/in/email),
        patch: %w(/sign/in/email),
        delete: %w(/sign/in/email),
      },
      bad_request: {
        get: %w(/sign/in /sign/up /sign/up/telephone/new /sign/up/requirements/email/birthdate
                /sign/up/guard/email /sign/oidc/handoff),
        patch: %w(/sign/up/requirements/email/birthdate),
        delete: %w(/sign/up/requirements/email/otp /sign/up/requirements/email/birthdate),
      },
      unprocessable_content: {
        get: %w(/sign/up/email/new /sign/up/requirements/email/otp),
        post: %w(/sign/up/email /sign/up/requirements/email/otp),
        patch: %w(/sign/up/requirements/email/otp),
      },
    }

    assert_no_enqueued_jobs do
      assert_no_difference [-> { ClientEmailCeremonyTransaction.count }, -> { ClientAuthCeremonySession.count }] do
        requests.each do |status, by_verb|
          by_verb.each do |verb, paths|
            paths.each do |path|
              public_send(verb, path, headers: navigation)

              assert_response status, "#{verb} #{path}"
              assert_nil response.location
              assert_includes response.headers.fetch("Cache-Control"), "no-store"
              assert_no_match(/(?:__Host-)?auth_sid=/, response.headers["Set-Cookie"].to_s)
            end
          end
        end
      end
    end

    assert_predicate ceremony.reload, :admitted?
    assert_not ceremony.authentication_evidence_recorded?
  end

  test "an admission request without a reference issues no Auth SID on either surface" do
    ["PUBLIC_AUTH_SERVICE_URL", "PUBLIC_AUTH_STAFF_URL"].each do |host_key|
      host! ENV.fetch(host_key)
      https!
      get "/ceremony", headers: { "Sec-Fetch-Mode" => "navigate", "Sec-Fetch-Dest" => "document" }

      assert_response :bad_request
      assert_nil response.location
      assert_nil response.headers["Set-Cookie"]
    end
  end

  test "direct provider requests and callbacks remain unavailable on their owning surface" do
    [
      ["PUBLIC_AUTH_SERVICE_URL", %w(google apple)],
      ["PUBLIC_AUTH_STAFF_URL", %w(entra)],
    ].each do |host_key, providers|
      host! ENV.fetch(host_key)
      https!
      providers.each do |provider|
        post "/social/#{provider}"

        assert_response :service_unavailable
        assert_equal "Service unavailable", response.body
        assert_nil response.headers["Location"]

        get "/social/#{provider}/callback", params: { code: "untrusted", state: "untrusted" }

        assert_response :service_unavailable
        assert_equal "Service unavailable", response.body
        assert_nil response.headers["Location"]
      end
    end
  end
  test "credential and ceremony continuations reject every supported HTTP action" do
    [
      ["PUBLIC_AUTH_SERVICE_URL", [
        [:post, "/sign/up/telephone"],
        [:get, "/sign/up/guard/apple"], [:get, "/sign/up/guard/google"],
        [:get, "/sign/in/email/new"], [:post, "/sign/in/email"],
        [:get, "/sign/in/email/edit"], [:patch, "/sign/in/email"], [:delete, "/sign/in/email"],
        [:get, "/sign/in/secret/new"],
        [:post, "/sign/in/secret"], [:get, "/sign/in/requirements"],
        [:get, "/sign/in/challenge"], [:delete, "/sign/in/challenge"],
        [:get, "/sign/in/challenge/passkey/new"], [:post, "/sign/in/challenge/passkey"],
        [:post, "/social/google/session"], [:post, "/social/google/registration"],
        [:post, "/social/apple/session"], [:post, "/social/apple/registration"],
        [:post, "/social/link_completion"],
        [:get, "/verification/totp/new"], [:post, "/verification/totp"],
        [:get, "/verification/emails/new"], [:post, "/verification/emails"],
        [:get, "/verification/emails/1/edit"], [:patch, "/verification/emails/1"],
        [:post, "/verification/emails/1/redelivery"],
        [:get, "/settings/totps/new"], [:post, "/settings/totps"],
        [:post, "/settings/totps/enrollment"], [:delete, "/settings/totps/enrollment"],
        [:get, "/settings/totps/handoff"], [:post, "/settings/totps/handoff"],
        [:get, "/settings/apple"], [:get, "/settings/apple/edit"],
        [:post, "/settings/apple"], [:delete, "/settings/apple"],
        [:get, "/settings/google"], [:get, "/settings/google/edit"],
        [:post, "/settings/google"], [:delete, "/settings/google"],
      ],],
      ["PUBLIC_AUTH_STAFF_URL", [
        [:get, "/sign/in/passkey/new"], [:post, "/sign/in/passkey/options"],
        [:post, "/sign/in/passkey/verification"], [:get, "/sign/in/requirements"],
        [:get, "/sign/in/emergency/passkey/new"], [:post, "/sign/in/emergency/passkey/options"],
        [:post, "/sign/in/emergency/passkey/verification"],
        [:get, "/social/entra/session/new"], [:post, "/social/entra/session"],
        [:get, "/social/entra/failure"],
      ],],
    ].each do |host_key, requests|
      host! ENV.fetch(host_key)
      https!
      requests.each do |verb, path|
        case verb
        when :get then get(path)
        when :post then post(path)
        when :patch then patch(path)
        when :delete then delete(path)
        else raise ArgumentError, "unsupported test request verb"
        end

        assert_equal 503, response.status, "#{host_key} #{verb} #{path}"
        assert_equal "Service unavailable", response.body
        assert_nil response.headers["Location"]
      end
    end
  end

  test "the retired App telephone registration guard is unavailable as a route" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    get "/sign/up/guard/telephone"

    assert_response :not_found
    assert_nil response.location
  end

  test "App sign-up has neither the retired sentry path nor an ingress route" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    %w(/sign/up/sentry /sign/up/ingress).each do |path|
      get path

      assert_response :not_found
      assert_nil response.location
    end
  end

  test "Org sign-up no longer routes the old sentry path" do
    host! ENV.fetch("PUBLIC_AUTH_STAFF_URL")
    https!
    get "/sign/up/sentry"

    assert_response :not_found
  end

  test "shared verification and continuation actions fail without consuming admission state" do
    ["PUBLIC_AUTH_SERVICE_URL", "PUBLIC_AUTH_STAFF_URL"].each do |host_key|
      host! ENV.fetch(host_key)
      https!
      read_paths = %w(/verification/handoff
                      /verification/passkey/new /verification/registration/passkey/new
                      /verification/registration/handoff)
      read_paths.concat(%w(/sign/up/ingress /sign/oidc/handoff)) if host_key == "PUBLIC_AUTH_STAFF_URL"
      read_paths.each do |path|
        get path

        assert_response :service_unavailable
      end
      write_paths = %w(/verification/cancellation /verification/handoff /verification/passkey
                       /verification/passkey/options /verification/registration/passkey
                       /verification/registration/passkey/options /verification/registration/handoff)
      write_paths << "/sign/cancellation" if host_key == "PUBLIC_AUTH_STAFF_URL"
      write_paths.each do |path|
        post path

        assert_response :service_unavailable
      end
    end
  end

  test "sign-up verification checkpoints cannot create accounts or credentials" do
    host! ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    https!
    %w(apple google telephone).each do |provider|
      %w(confirmation birthdate otp passkey secret).each do |checkpoint|
        next if %w(apple google).include?(provider) && %w(otp passkey secret).include?(checkpoint)
        next if provider == "telephone" && checkpoint == "confirmation"

        path = "/sign/up/requirements/#{provider}/#{checkpoint}"
        get path

        assert_response :service_unavailable
        patch path

        assert_response :service_unavailable
        delete path

        assert_response :service_unavailable
      end
    end
    %w(/sign/up/requirements/telephone/otp
       /sign/up/requirements/telephone/passkey /sign/up/requirements/telephone/secret
       /sign/up/requirements/telephone/secret/reattempt).each do |path|
      post path

      assert_response :service_unavailable
    end
  end

  test "retired preference APIs expose no account preference reader or writer" do
    ["PUBLIC_AUTH_SERVICE_URL", "PUBLIC_AUTH_STAFF_URL"].each do |host_key|
      host! ENV.fetch(host_key)
      https!
      %w(/api/v0/preferences/theme /api/v0/preferences/cookie).each do |path|
        get path

        assert_response :not_found
        assert_nil response.headers["Location"]
        patch path, params: { theme: "dark", consent: "accepted" }

        assert_response :not_found
        assert_nil response.headers["Location"]
      end
    end
  end

  test "public JWKS remain available on both Auth surfaces" do
    ["PUBLIC_AUTH_SERVICE_URL", "PUBLIC_AUTH_STAFF_URL"].each do |host_key|
      host! ENV.fetch(host_key)
      https!
      get "/.well-known/jwks.json"

      assert_response :ok
      assert_predicate response.parsed_body.fetch("keys"), :present?
    end
  end

  test "unsafe unavailable requests retain Rails forgery protection" do
    original = Auth::App::UnavailableCeremoniesController.allow_forgery_protection
    Auth::App::UnavailableCeremoniesController.allow_forgery_protection = true
    host!(ENV.fetch("PUBLIC_AUTH_SERVICE_URL"))
    https!
    post("/social/google", headers: { "Origin" => "https://attacker.example" })

    assert_response :unprocessable_content
    assert_not_equal "Service unavailable", response.body
  ensure
    Auth::App::UnavailableCeremoniesController.allow_forgery_protection = original
  end
end
