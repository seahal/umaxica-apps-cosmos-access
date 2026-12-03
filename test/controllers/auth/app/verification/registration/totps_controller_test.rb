# frozen_string_literal: true

require "test_helper"
require "rotp"

class Auth::App::Verification::Registration::TotpsControllerTest < ActionController::TestCase
  setup do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Accept"] = "text/html"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
  end

  test "start, bind the displayed seed, confirm its first code and return only a completion reference" do
    attempt = SecureRandom.urlsafe_base64(32)
    subject = PublicId.generate
    result_ref = SecureRandom.hex(32)
    calls = []
    proof_api = ClientAuthApiClient.new
    call_proof =
      lambda do |operation:, attributes:|
        calls << [operation, attributes.stringify_keys]
        claims =
          if operation == "first_method_admission"
            { "result" => "admitted", "sub" => subject, "deadline" => 5.minutes.from_now.to_i }
          else
            { "result" => "candidate_received", "result_ref" => result_ref }
          end
        ClientAuthApiClient::Result.new(status: :verified, claims:, reason: nil)
      end

    proof_api.stub(:call, call_proof) do
      ClientAuthApiClient.stub(:new, -> { proof_api }) do
        assert_no_difference("ClientFirstTotpEnrollment.count") { get :new, params: { attempt_ref: attempt } }
        assert_response :success
        assert_includes response.headers.fetch("Cache-Control"), "no-store"
        assert_select "input[name=attempt_ref][value=?]", attempt
        post :create, params: { attempt_ref: attempt, ri: "jp" }

        assert_redirected_to auth_app_verification_registration_totp_path(ri: "jp"), status: :see_other
        get :show

        assert_response :success
        seed = css_select("dd code").first.text

        assert_match(/\A[A-Z2-7]{32}\z/, seed)
        assert_not_includes session.to_hash.values, seed
        patch :update, params: { otp_code: "invalid" }

        assert_response :unprocessable_content
        assert_select "[role=alert]"
        assert_equal 1, calls.size
        moment = Time.current
        OpBaseAppRecord.stub(:database_now, moment) do
          patch :update, params: { otp_code: ROTP::TOTP.new(seed).at(moment), ri: "jp" }
        end

        assert_redirected_to "#{JumpRtSurface.return_origin("BASE_APP")}/identity/totp/enrollment/completion?" \
                             "result_ref=#{result_ref}&ri=jp", status: :see_other
        assert_equal %w(first_method_admission first_totp_candidate), calls.map(&:first)
        submitted = calls.last.last

        assert_equal attempt, submitted.fetch("attempt_ref")
        assert_equal subject, submitted.fetch("sub")
        assert_equal seed, submitted.fetch("totp_seed")
        assert_equal calls.first.last.fetch("cer"), submitted.fetch("cer")
        assert_equal 0, submitted.fetch("totp_at") % 30
        get :show

        assert_response :success
        assert_not_includes response.body, seed
        patch :update

        assert_response :see_other
        assert_equal 2, calls.size
      end
    end
  end

  test "the same browser retries a lost admission and reuses the first seed and remaining attempts" do
    attempt = SecureRandom.urlsafe_base64(32)
    calls = []
    deadline = 5.minutes.from_now.to_i
    subject = PublicId.generate
    client = ClientAuthApiClient.new
    admission =
      lambda do |operation:, attributes:|
        calls << [operation, attributes]
        if calls.one?
          ClientAuthApiClient::Result.new(status: :unavailable, claims: nil, reason: "timeout")
        else
          ClientAuthApiClient::Result.new(
            status: :verified, claims: { "result" => "admitted", "sub" => subject, "deadline" => deadline },
            reason: nil,
          )
        end
      end

    client.stub(:call, admission) do
      ClientAuthApiClient.stub(:new, -> { client }) do
        get :new, params: { attempt_ref: attempt }

        assert_response :success
        assert_no_difference("ClientFirstTotpEnrollment.count") { post :create, params: { attempt_ref: attempt } }
        assert_response :service_unavailable
        assert_difference("ClientFirstTotpEnrollment.count", 1) { post :create, params: { attempt_ref: attempt } }
        assert_response :see_other
        get :show
        seed = css_select("dd code").first.text
        patch :update, params: { otp_code: "invalid" }

        assert_response :unprocessable_content
        assert_no_difference("ClientFirstTotpEnrollment.count") { post :create, params: { attempt_ref: attempt } }
        assert_response :see_other
        get :show

        assert_equal seed, css_select("dd code").first.text
        assert_equal 1, ClientFirstTotpEnrollment.find_by!(attempt_digest: Digest::SHA256.hexdigest(attempt)).failures
        assert_equal [calls.first, calls.first, calls.first], calls
      end
    end
  end

  test "a different Access browser cannot read a seed or submit a code" do
    key = SecureRandom.urlsafe_base64(32)
    ClientFirstTotpEnrollment.issue!(
      browser_key: key, reference: SecureRandom.urlsafe_base64(32), ceremony: SecureRandom.hex(32),
      subject: PublicId.generate, expires_at: 5.minutes.from_now,
    )
    session[Auth::App::Verification::Registration::TotpsController::SESSION_KEY] = SecureRandom.urlsafe_base64(32)
    get :show

    assert_response :forbidden
    assert_empty response.body
    patch :update, params: { otp_code: "123456" }

    assert_response :forbidden
  end

  test "registration cancellation route keeps the App endpoint contract" do
    route = Rails.application.routes.recognize_path(
      "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}/verification/registration/totp/cancellation", method: :post,
    )

    assert_equal "auth/app/verification/registration/totps", route.fetch(:controller)
    assert_equal "cancel", route.fetch(:action)
  end

  test "admission and setup pages offer a cancellation that posts to Access" do
    attempt = SecureRandom.urlsafe_base64(32)
    get :new, params: { attempt_ref: attempt, ri: "jp" }

    assert_select "form[action=?]", auth_app_verification_registration_totp_cancellation_path(ri: "jp") do
      assert_select "input[name=attempt_ref][value=?]", attempt
    end

    key = SecureRandom.urlsafe_base64(32)
    ClientFirstTotpEnrollment.issue!(
      browser_key: key, reference: attempt, ceremony: SecureRandom.hex(32),
      subject: PublicId.generate, expires_at: 5.minutes.from_now,
    )
    session[Auth::App::Verification::Registration::TotpsController::SESSION_KEY] = key
    get :show, params: { ri: "jp" }

    assert_select "form[action=?]", auth_app_verification_registration_totp_cancellation_path(ri: "jp")
  end

  test "cancellation discards the bound enrollment and returns an RP error" do
    key = SecureRandom.urlsafe_base64(32)
    enrollment = ClientFirstTotpEnrollment.issue!(
      browser_key: key, reference: SecureRandom.urlsafe_base64(32), ceremony: SecureRandom.hex(32),
      subject: PublicId.generate, expires_at: 5.minutes.from_now,
    )
    session[Auth::App::Verification::Registration::TotpsController::SESSION_KEY] = key
    post :cancel, params: { ri: "us" }

    assert_redirected_to "#{JumpRtSurface.return_origin("BASE_APP")}/identity/totp/enrollment/completion?" \
                         "error=access_denied&ri=us", status: :see_other
    assert_nil session[Auth::App::Verification::Registration::TotpsController::SESSION_KEY]
    assert_not ClientFirstTotpEnrollment.exists?(enrollment.id)
    get :show

    assert_response :forbidden
  end

  test "cancellation from the admission page returns an RP error without an enrollment" do
    assert_no_difference("ClientFirstTotpEnrollment.count") do
      post :cancel, params: { attempt_ref: SecureRandom.urlsafe_base64(32), ri: "jp" }
    end

    assert_redirected_to "#{JumpRtSurface.return_origin("BASE_APP")}/identity/totp/enrollment/completion?" \
                         "error=access_denied&ri=jp", status: :see_other
  end

  test "cancellation without browser state refuses a missing or malformed attempt reference" do
    post :cancel

    assert_response :bad_request
    post :cancel, params: { attempt_ref: "short" }

    assert_response :bad_request
  end

  test "cancellation leaves another browser's enrollment intact" do
    enrollment = ClientFirstTotpEnrollment.issue!(
      browser_key: SecureRandom.urlsafe_base64(32), reference: SecureRandom.urlsafe_base64(32),
      ceremony: SecureRandom.hex(32), subject: PublicId.generate, expires_at: 5.minutes.from_now,
    )
    session[Auth::App::Verification::Registration::TotpsController::SESSION_KEY] = SecureRandom.urlsafe_base64(32)
    post :cancel

    assert_response :see_other
    assert ClientFirstTotpEnrollment.exists?(enrollment.id)
  end

  test "restarting a verified attempt does not continue without a new code" do
    attempt = SecureRandom.urlsafe_base64(32)
    subject = PublicId.generate
    result_ref = SecureRandom.hex(32)
    calls = []
    proof_api = ClientAuthApiClient.new
    call_proof =
      lambda do |operation:, attributes:|
        calls << operation
        claims =
          if operation.end_with?("_admission")
            { "result" => "admitted", "sub" => subject, "deadline" => 5.minutes.from_now.to_i }
          else
            { "result" => "candidate_received", "result_ref" => result_ref }
          end
        ClientAuthApiClient::Result.new(status: :verified, claims:, reason: nil)
      end

    proof_api.stub(:call, call_proof) do
      ClientAuthApiClient.stub(:new, -> { proof_api }) do
        post :create, params: { attempt_ref: attempt }
        get :show
        seed = css_select("dd code").first.text
        moment = Time.current
        OpBaseAppRecord.stub(:database_now, moment) do
          patch :update, params: { otp_code: ROTP::TOTP.new(seed).at(moment) }
        end

        assert_response :see_other

        assert_no_difference("ClientFirstTotpEnrollment.count") { post :create, params: { attempt_ref: attempt } }
        assert_response :forbidden
        assert_equal %w(first_method_admission first_totp_candidate), calls

        replacement = SecureRandom.urlsafe_base64(32)
        post :create, params: { attempt_ref: replacement, flow: "addition" }

        assert_response :see_other
        get :show
        replacement_seed = css_select("dd code").first.text

        assert_not_equal seed, replacement_seed
        patch :update

        assert_response :unprocessable_content
        assert_equal %w(first_method_admission first_totp_candidate settings_totp_admission), calls
        assert_equal "same-origin", response.headers["Referrer-Policy"]
      end
    end
  end
end
