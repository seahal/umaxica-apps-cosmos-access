# frozen_string_literal: true

require "test_helper"

class Auth::App::Verification::Registration::TelephonesControllerTest < ActionController::TestCase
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
      when "settings_telephone_admission"
        unless attributes.fetch(:attempt_ref) == reference && attributes.keys.sort == %i(attempt_ref cer)
          raise ArgumentError, "Unexpected admission"
        end

        @ceremony = attributes.fetch(:cer)
        ClientAuthApiClient::Result.new(
          status: :verified, claims: { "sub" => subject, "deadline" => 5.minutes.from_now.to_i }, reason: nil,
        )
      when "settings_telephone_candidate"
        unless attributes.fetch(:cer) == @ceremony && attributes.fetch(:sub) == subject &&
            attributes.fetch(:attempt_ref) == reference
          raise ArgumentError, "Unbound result"
        end

        @candidate = attributes.fetch(:telephone)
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

  test "addition sends one SMS code, verifies it and returns to the Base telephone completion" do
    peer = EnrollmentPeer.new
    get :new, params: { attempt_ref: peer.reference, flow: "addition", ri: "jp" }

    assert_response :success
    assert_select "input[type=tel]", count: 1

    ClientAuthApiClient.stub(:new, -> { peer }) do
      assert_enqueued_jobs 1, only: Outbound::SmsDeliveryJob do
        post :create, params: { attempt_ref: peer.reference, flow: "addition", telephone: "+81 90-1234-5678", ri: "jp" }
      end

      assert_response :see_other
      job = enqueued_jobs.reverse.find { |entry| entry.fetch(:job) == Outbound::SmsDeliveryJob }
      options = ActiveJob::Arguments.deserialize(job.fetch(:args)).last
      code = OutboundSensitivePayload.decrypt_sms_delivery(options.fetch(:encrypted_payload)).fetch(:otp_code)
      perform_enqueued_jobs(only: Outbound::SmsDeliveryJob)

      get :edit

      assert_select "input[autocomplete=one-time-code]", count: 1
      patch :update, params: { otp_code: format("%06d", (code.to_i + 1) % 1_000_000) }

      assert_response :unprocessable_content
      assert_nil peer.candidate
      patch :update, params: { otp_code: code, ri: "jp" }

      completion = "#{JumpRtSurface.return_origin("BASE_APP")}/identity/telephone/enrollment/completion"

      assert_redirected_to "#{completion}?result_ref=#{peer.result_ref}&ri=jp"
      assert_equal "+819012345678", peer.candidate
    end
  end

  test "cancellation before and after admission returns access_denied to Base" do
    peer = EnrollmentPeer.new
    post :cancel, params: { attempt_ref: peer.reference, ri: "jp" }

    completion = "#{JumpRtSurface.return_origin("BASE_APP")}/identity/telephone/enrollment/completion"

    assert_redirected_to "#{completion}?error=access_denied&ri=jp"
  end

  test "a request without the addition flow is refused" do
    get :new, params: { attempt_ref: SecureRandom.urlsafe_base64(32), ri: "jp" }

    assert_response :bad_request
  end
end
