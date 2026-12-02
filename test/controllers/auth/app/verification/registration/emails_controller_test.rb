# frozen_string_literal: true

require "test_helper"

class Auth::App::Verification::Registration::EmailsControllerTest < ActionController::TestCase
  include ActiveJob::TestHelper

  class EnrollmentPeer
    attr_reader :subject, :reference, :result_ref, :candidate

    def initialize
      @subject = PublicId.generate
      @reference = SecureRandom.urlsafe_base64(32)
      @result_ref = SecureRandom.hex(32)
    end

    public

    def call(operation:, attributes:)
      case operation
      when "first_method_admission"
        unless attributes.fetch(:attempt_ref) == reference && attributes.fetch(:method) == "email"
          raise ArgumentError, "Unexpected attempt"
        end

        @ceremony = attributes.fetch(:cer)
        ClientAuthApiClient::Result.new(
          status: :verified,
          claims: { "sub" => subject, "deadline" => 5.minutes.from_now.to_i }, reason: nil,
        )
      when "first_email_candidate"
        unless attributes.fetch(:cer) == @ceremony && attributes.fetch(:sub) == subject &&
            attributes.fetch(:attempt_ref) == reference
          raise ArgumentError, "Unbound result"
        end

        @candidate = attributes.fetch(:email)
        ClientAuthApiClient::Result.new(status: :verified, claims: { "result_ref" => result_ref }, reason: nil)
      else
        raise ArgumentError, "Unexpected enrollment operation"
      end
    end
  end

  setup do
    @request.host = ENV.fetch("PUBLIC_AUTH_SERVICE_URL")
    @request.env["HTTPS"] = "on"
    @request.headers["Accept"] = "text/html"
    @request.headers["Sec-Fetch-Mode"] = "navigate"
    @request.headers["Sec-Fetch-Dest"] = "document"
  end

  test "the signed admission sends one code, verifies the candidate and returns the bound result" do
    peer = EnrollmentPeer.new
    get :new, params: { attempt_ref: peer.reference, ri: "jp" }

    assert_response :success
    assert_select "input[type=email]", count: 1

    ClientAuthApiClient.stub(:new, -> { peer }) do
      assert_enqueued_jobs 1, only: OtpMailDeliveryJob do
        post :create, params: { attempt_ref: peer.reference, email: "First-Email@Example.test", ri: "jp" }
      end

      assert_response :see_other
      email = "first-email@example.test"
      job = enqueued_jobs.reverse.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
      options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
      code = OutboundSensitivePayload.decrypt_email_otp(options.fetch(:params).fetch(:encrypted_hotp_token))

      Email::App::OtpMailer.stub(:delivery_method, :test) do
        assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
          perform_enqueued_jobs(only: OtpMailDeliveryJob)
        end
      end
      assert_equal [email], ActionMailer::Base.deliveries.last.to

      get :edit

      assert_select "input[autocomplete=one-time-code]", count: 1
      patch :update, params: { otp_code: format("%06d", (code.to_i + 1) % 1_000_000) }

      assert_response :unprocessable_content
      assert_nil peer.candidate
      patch :update, params: { otp_code: code, ri: "jp" }

      completion = "#{JumpRtSurface.return_origin("BASE_APP")}/identity/first_enrollments/email/completion"

      assert_redirected_to(
        "#{completion}?result_ref=#{peer.result_ref}&ri=jp",
        status: :see_other,
      )
      assert_equal email, peer.candidate
      patch :update, params: { otp_code: code }

      assert_response :forbidden
    end
  end

  test "first email enrollment redelivery allows three resends and refuses the next request" do
    peer = EnrollmentPeer.new
    ClientAuthApiClient.stub(:new, -> { peer }) do
      post :create, params: { attempt_ref: peer.reference, email: "resend@example.test" }
    end
    transaction = ClientEmailCeremonyTransaction.find_by!(
      transaction_id: session.dig(
        Auth::App::Verification::Registration::EmailsController::STATE, "transaction",
      ),
    )
    issued_at = transaction.otp_issued_at

    1.upto(ContactOtpTimingValue::RESEND_LIMIT) do |resend_number|
      ClientEmailCeremonyTransaction.stub(
        :database_now, issued_at + (ContactOtpTimingValue::SEND_COOLDOWN * resend_number),
      ) do
        post :redeliver, params: { attempt_ref: peer.reference, ri: "jp" }
      end

      assert_response :see_other
      assert_equal resend_number, transaction.reload.otp_resend_count
    end

    assert_no_enqueued_jobs do
      post :redeliver, params: { attempt_ref: peer.reference, ri: "jp" }
    end
    assert_response :unprocessable_content
    assert_select "p[role=alert]", text: I18n.t("otp.resend.limit_reached")
    assert_select "form[action=?]", auth_app_verification_registration_email_cancellation_path(ri: "jp")
    assert_equal ContactOtpTimingValue::RESEND_LIMIT, transaction.reload.otp_resend_count
  end

  { immediately_before: -1, at: 0, immediately_after: 1 }.each do |boundary, offset|
    test "first email enrollment proof #{boundary} ten-minute expiry uses the nearest microsecond" do
      now = ClientEmailCeremonyTransaction.database_now
      email = "first-email-boundary@example.test"
      subject = PublicId.generate
      ceremony = SecureRandom.hex(32)
      reference = SecureRandom.urlsafe_base64(32)
      transaction_ref =
        ClientEmailCeremonyTransaction.stub(:database_now, now) do
          FirstEmailEnrollmentChallenge.issue!(
            actor_ref: subject, ceremony:, reference:, email:, expires_at: now + 15.minutes,
          )
        end
      job = enqueued_jobs.reverse.find { |entry| entry.fetch(:job) == OtpMailDeliveryJob }
      options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
      code = OutboundSensitivePayload.decrypt_email_otp(options.fetch(:params).fetch(:encrypted_hotp_token))
      transaction = ClientEmailCeremonyTransaction.find_by!(transaction_id: transaction_ref)

      assert_equal now + 10.minutes, transaction.otp_expires_at
      state = {
        "transaction" => transaction_ref,
        "reference" => reference,
        "subject" => subject,
        "ceremony" => ceremony,
        "email" => email,
      }
      decision_time = now + 10.minutes + Rational(offset, 1_000_000)

      ClientEmailCeremonyTransaction.stub(:database_now, decision_time) do
        assert_equal offset.negative?, FirstEmailEnrollmentChallenge.verified?(state:, code:)
      end
      assert_equal offset.negative?, transaction.reload.otp_consumed_at.present?
    end
  end

  test "malformed references and missing browser state cannot reach proof execution" do
    get :new, params: { attempt_ref: "x" }

    assert_response :bad_request
    assert_no_enqueued_jobs do
      post :create, params: { attempt_ref: "", email: "first@example.test" }
    end
    assert_response :bad_request
    patch :update, params: { otp_code: "000000" }

    assert_response :forbidden
  end

  test "registration cancellation route keeps the App endpoint contract" do
    route = Rails.application.routes.recognize_path(
      "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}/verification/registration/email/cancellation", method: :post,
    )

    assert_equal "auth/app/verification/registration/emails", route.fetch(:controller)
    assert_equal "cancel", route.fetch(:action)

    redelivery_route = Rails.application.routes.recognize_path(
      "https://#{ENV.fetch("PUBLIC_AUTH_SERVICE_URL")}/verification/registration/email/redelivery", method: :post,
    )

    assert_equal "auth/app/verification/registration/emails", redelivery_route.fetch(:controller)
    assert_equal "redeliver", redelivery_route.fetch(:action)
  end

  test "cancellation after the code is sent drops browser state and returns an RP error" do
    peer = EnrollmentPeer.new
    ClientAuthApiClient.stub(:new, -> { peer }) do
      post :create, params: { attempt_ref: peer.reference, email: "first@example.test" }
    end
    get :edit, params: { ri: "jp" }

    assert_select "form[action=?]", auth_app_verification_registration_email_cancellation_path(ri: "jp")
    post :cancel, params: { ri: "jp" }

    assert_redirected_to "#{JumpRtSurface.return_origin("BASE_APP")}/identity/first_enrollments/email/completion?" \
                         "error=access_denied&ri=jp", status: :see_other
    assert_nil session[Auth::App::Verification::Registration::EmailsController::STATE]
    patch :update, params: { otp_code: "000000" }

    assert_response :forbidden
  end

  test "cancellation from the admission page posts its reference and returns an RP error" do
    reference = SecureRandom.urlsafe_base64(32)
    get :new, params: { attempt_ref: reference, ri: "us" }

    assert_select "form[action=?]", auth_app_verification_registration_email_cancellation_path(ri: "us") do
      assert_select "input[name=attempt_ref][value=?]", reference
    end
    post :cancel, params: { attempt_ref: reference, ri: "us" }

    assert_redirected_to "#{JumpRtSurface.return_origin("BASE_APP")}/identity/first_enrollments/email/completion?" \
                         "error=access_denied&ri=us", status: :see_other
  end

  test "cancellation without browser state refuses a missing or malformed attempt reference" do
    post :cancel

    assert_response :bad_request
    post :cancel, params: { attempt_ref: "short" }

    assert_response :bad_request
  end
end
