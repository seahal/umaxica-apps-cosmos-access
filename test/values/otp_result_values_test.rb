# frozen_string_literal: true

require "test_helper"

# Status classification shared by every OTP verification result: only a fresh `verified` is a
# success, while `already_verified` still counts as verified evidence; any other status is neither.
class OtpResultValuesTest < ActiveSupport::TestCase
  {
    EmailSignUpOtpVerificationResult => :email,
    TelephoneSignUpOtpVerificationResult => :telephone,
    EmailCredentialRegistrationOtpVerificationResult => :email,
    TelephoneCredentialRegistrationOtpVerificationResult => :telephone,
    AuthEmailOtpVerificationResult => :contact,
  }.each do |result_class, contact_field|
    test "#{result_class.name} separates success from verified evidence by status" do
      verified = result_class.new(:status => :verified, contact_field => "contact")
      already = result_class.new(:status => :already_verified, contact_field => "contact")
      rejected = result_class.new(:status => :invalid_code, contact_field => "contact")

      assert_predicate verified, :success?
      assert_predicate verified, :verified_evidence?
      assert_not_predicate already, :success?
      assert_predicate already, :verified_evidence?
      assert_not_predicate rejected, :success?
      assert_not_predicate rejected, :verified_evidence?
    end
  end

  test "an issued credential registration OTP is a success and never exposes its secrets" do
    issued = EmailCredentialRegistrationOtpIssueResult.new(status: :issued, transaction: "tx-secret", code: "123456")
    refused = EmailCredentialRegistrationOtpIssueResult.new(status: :rate_limited, transaction: nil, code: nil)

    assert_predicate issued, :success?
    assert_not_predicate refused, :success?
    assert_equal(
      "#<EmailCredentialRegistrationOtpIssueResult status=issued transaction=[FILTERED] code=[FILTERED]>",
      issued.inspect,
    )
    assert_no_match(/tx-secret|123456/, issued.inspect)
  end

  test "sign entry availability distinguishes allowed, blocked and any other state" do
    allowed = SignEntryAvailabilityStateValue.new(
      state: SignEntryAvailabilityStateValue::ALLOWED, surface: :app,
      flow: :sign_in,
    )
    blocked = SignEntryAvailabilityStateValue.new(
      state: SignEntryAvailabilityStateValue::BLOCKED, surface: :app,
      flow: :sign_in,
    )
    other = SignEntryAvailabilityStateValue.new(state: :UNKNOWN, surface: :app, flow: :sign_in)

    assert_predicate allowed, :available?
    assert_not_predicate allowed, :blocked?
    assert_predicate blocked, :blocked?
    assert_not_predicate blocked, :available?
    assert_not_predicate other, :available?
    assert_not_predicate other, :blocked?
  end

  test "health probe paths match only the exact probe endpoints" do
    probe = ActionDispatch::Request.new(Rack::MockRequest.env_for("/health/readiness"))
    nested = ActionDispatch::Request.new(Rack::MockRequest.env_for("/health/readiness/extra"))
    other = ActionDispatch::Request.new(Rack::MockRequest.env_for("/healthz"))

    assert HealthProbePaths.probe?(probe)
    assert_not HealthProbePaths.probe?(nested)
    assert_not HealthProbePaths.probe?(other)
  end
end
