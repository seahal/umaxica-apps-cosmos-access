# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

class OpenTelemetryInitializerTest < ActiveSupport::TestCase
  test "uses explicit instrumentation list instead of use_all and scrubs spans" do
    source = Rails.root.join("config/initializers/opentelemetry.rb").read

    assert_no_match(/c\.use_all/, source)
    assert_includes source, 'c.use("OpenTelemetry::Instrumentation::Rack")'
    assert_includes source, 'c.use("OpenTelemetry::Instrumentation::ActiveRecord")'
    assert_includes source, "ObservabilitySpanScrubber"
    assert_includes source, 'return if open_telemetry.nil? || open_telemetry == "false"'
    assert_includes source, 'unless open_telemetry == "true"'
  end

  test "configures ActionMailer instrumentation with fixed pre-export allowlists" do
    source = Rails.root.join("config/initializers/opentelemetry.rb").read

    assert_match(
      /c\.use\(\s*"OpenTelemetry::Instrumentation::ActionMailer".*?email_address:\s*:omit/m,
      source,
    )
    assert_includes source, "notification_payload_transform:"
    assert_includes source, "process_payload_transform:"
    assert_includes source, '"email.x_mailer"'
    assert_includes source, ":mailer"
    assert_includes source, ":action"
    assert_not_includes source, "email.subject"
    assert_not_includes source, "email.to.address"
    assert_not_includes source, "email.from.address"
    assert_not_includes source, ":args"
  end

  test "scrubs sensitive span attributes" do
    span = Struct.new(:attributes).new(
      {
        "http.url" => "https://example.com/path?token=secret",
        "http.request.header.authorization" => "Bearer secret",
        "http.response.header.set-cookie" => "session=secret",
        "custom" => { cookie: "secret" },
      },
    )

    span = ObservabilitySpanScrubber.scrub(span)

    assert_equal "[FILTERED]", span.attributes["http.url"]
    assert_equal "[FILTERED]", span.attributes["http.request.header.authorization"]
    assert_equal "[FILTERED]", span.attributes["http.response.header.set-cookie"]
    assert_equal "[FILTERED]", span.attributes["custom"][:cookie]
  end

  test "scrubs attributes and exception events before registering the OTLP exporter" do
    source = Rails.root.join("config/initializers/opentelemetry.rb").read
    scrubber_registration = source.index("c.add_span_processor(")
    exporter_registration = source.index("OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new")

    assert_operator scrubber_registration, :<, exporter_registration
    assert_includes source, "OpenTelemetry::Exporter::OTLP::Exporter.new"

    event = Struct.new(:name, :attributes).new(
      "exception",
      { "exception.message" => "token=private-token at /callback?code=private-code" }.freeze,
    )
    span = Struct.new(:attributes, :events).new(
      { "http.url" => "https://example.test/callback?state=private-state" },
      [event],
    )

    scrubbed = ObservabilitySpanScrubber.scrub(span)
    exported = { attributes: scrubbed.attributes, events: scrubbed.events.map(&:attributes) }

    assert_equal "[FILTERED]", exported.fetch(:attributes).fetch("http.url")
    assert_equal "[FILTERED] at /callback", exported.fetch(:events).first.fetch("exception.message")
  end
end
