# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class SettingsSocialLinkCandidateOperationTest < ActiveSupport::TestCase
  test "submits verified facts and returns only the public flow handle" do
    provider = "google"
    principal = ExternalAuthentication::VerifiedPrincipal.new(
      provider:, subject: "provider-subject", issuer: "https://accounts.google.com", audience: "client-audience",
      verified_at: Time.current, verification_authority: "omniauth",
    )
    admission = admission_for(provider)
    api = Minitest::Mock.new
    api.expect(
      :call, candidate_result(admission), [], operation: "settings_social_link_candidate",
                                              attributes: {
                                                attempt_ref: admission.attempt_ref,
                                                sub: admission.client_ref,
                                                provider:,
                                                outcome: "verified",
                                                provider_issuer: principal.issuer,
                                                provider_subject: principal.subject,
                                                provider_audience: principal.audience,
                                              },
    )
    destination = SettingsSocialLinkCandidateOperation.call(admission:, outcome: "verified", principal:, api:)
    uri = URI.parse(destination)

    assert_equal "/identity/social/completion", uri.path
    assert_equal(
      { "flow_id" => admission.flow_id, "flow_version" => "2" },
      URI.decode_www_form(uri.query).to_h,
    )
    assert_mock api
    assert_raises(SettingsSocialLinkCandidateOperation::Refused) do
      SettingsSocialLinkCandidateOperation.call(
        admission: admission_for("apple"), outcome: "verified", principal:,
        api:,
      )
    end
  end

  private

  def admission_for(provider)
    SettingsSocialLinkAdmissionOperation::Admission.new(
      attempt_ref: "a" * 43, flow_id: "b" * 21, client_ref: "client", provider:, expires_at: 5.minutes.from_now,
    )
  end

  def candidate_result(admission)
    ClientAuthApiClient::Result.new(
      status: :verified, reason: nil, claims: {
        "result" => "candidate_received",
        "flow" => { "id" => admission.flow_id, "version" => 2 },
        "result_ref" => "c" * 43,
      },
    )
  end
end
