# frozen_string_literal: true

require "test_helper"

class WebauthnDiagnosticRedactionTest < ActiveSupport::TestCase
  def response_fields
    %w(rawId clientDataJSON authenticatorData signature userHandle attestationObject)
      .index_with { |key| "fixture-#{key}" }
  end

  test "Rails filters bare WebAuthn fields and credential wrappers" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    fields = response_fields.merge("credential" => response_fields, "public_id" => "fixture-public-id")
    filtered = filter.filter(fields)

    assert_equal fields.keys.excluding("public_id").index_with("[FILTERED]"), filtered.except("public_id")
    assert_equal "fixture-public-id", filtered.fetch("public_id")

    assert_equal "[FILTERED]", filter.filter("type" => "public-key", "id" => "fixture-id").fetch("id")
    assert_equal "fixture-id", filter.filter("id" => "fixture-id").fetch("id")
  end

  test "Sentry before_send scrubs WebAuthn fields in request data extras and breadcrumbs" do
    request = Struct.new(:url, :query_string, :env, :data, :headers, :cookies).new(
      nil, nil, nil, { "type" => "public-key", "id" => "fixture-id", "response" => response_fields }, nil, nil,
    )
    breadcrumb = Sentry::Breadcrumb.new(data: { "credential" => response_fields })
    extra = { "assertion_json" => JSON.generate(response_fields), "public_id" => "fixture-public-id" }
    event = Struct.new(:request, :extra, :tags, :user, :breadcrumbs).new(request, extra, nil, nil, [breadcrumb])
    scrubbed = Sentry.configuration.before_send.call(event, nil)

    assert_equal response_fields.keys.index_with("[FILTERED]"), scrubbed.request.data.fetch("response")
    assert_equal "[FILTERED]", scrubbed.request.data.fetch("id")
    assert_equal({ "assertion_json" => "[FILTERED]", "public_id" => "fixture-public-id" }, scrubbed.extra)
    assert_equal({ "credential" => "[FILTERED]" }, scrubbed.breadcrumbs.first.data)
  end

  test "trace attributes omit bare WebAuthn fields without masking ordinary IDs" do
    fields = response_fields.transform_keys { |name| "auth.#{name}" }
    span = Struct.new(:attributes).new(fields.merge("public_id" => "fixture-public-id"))

    scrubbed = ObservabilitySpanScrubber.scrub(span)

    assert_equal fields.keys.index_with("[FILTERED]"), scrubbed.attributes.except("public_id")
    assert_equal "fixture-public-id", scrubbed.attributes.fetch("public_id")
  end
end
