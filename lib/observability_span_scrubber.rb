# frozen_string_literal: true

require_relative "observability_redactor"

module ObservabilitySpanScrubber
  module_function

  SENSITIVE_ATTRIBUTE_KEYS = %w(
    http.url http.target http.route http.request.body http.request.method
    http.request.header.authorization http.request.header.cookie
    http.response.header.set_cookie
    url uri request_uri original_url query_string
    authorization cookie set_cookie token access_token id_token refresh_token
  ).freeze

  def scrub(span)
    scrub_attribute_collection(span, :attributes)
    scrub_events(span)

    span
  end

  def scrub_attribute(key, value)
    return ObservabilityRedactor::REDACTED if sensitive_attribute_key?(key)

    case value
    when Hash, Array, String
      ObservabilityRedactor.scrub(value)
    else
      value
    end
  end

  def sensitive_attribute_key?(key)
    normalized = key.to_s.tr("-", "_").downcase
    return true if SENSITIVE_ATTRIBUTE_KEYS.include?(normalized)
    return true if ObservabilityRedactor::WEBAUTHN_FIELD_PATTERN.match?(normalized.split(".").last)
    return true if normalized.start_with?("email.") && normalized != "email.x_mailer"
    return true if normalized == "args" || normalized.end_with?(".args")

    normalized.include?("authorization") || normalized.include?("cookie")
  end

  def scrub_attribute_collection(object, name)
    return unless object.respond_to?(name)

    attributes = object.public_send(name)
    return unless attributes.is_a?(Hash)

    scrubbed_attributes =
      attributes.each_with_object({}) do |(key, value), result|
        result[key] = scrub_attribute(key, value)
      end

    writer = "#{name}="
    if object.respond_to?(writer)
      object.public_send(writer, scrubbed_attributes)
    else
      object.instance_variable_set("@#{name}", scrubbed_attributes)
    end
  end

  def scrub_events(span)
    return unless span.respond_to?(:events)

    events = span.events
    return unless events.respond_to?(:each)

    events.each do |event|
      if event.is_a?(Hash)
        event.replace(ObservabilityRedactor.scrub(event))
      elsif event.respond_to?(:attributes)
        scrub_attribute_collection(event, :attributes)
        scrub_event_name(event)
      end
    end
  end

  def scrub_event_name(event)
    return unless event.respond_to?(:name) && event.respond_to?(:name=)

    event.name = ObservabilityRedactor.scrub(event.name) if event.name.is_a?(String)
  end
end
