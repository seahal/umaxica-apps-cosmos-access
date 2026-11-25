# frozen_string_literal: true

require Rails.root.join("lib/observability_redactor").to_s

stacktrace_frame_attributes = %i(abs_path filename function context_line pre_context post_context vars).freeze

scrub_exception_interface =
  lambda do |exception|
    if exception.is_a?(Hash)
      exception.replace(ObservabilityRedactor.scrub(exception))
    elsif exception.respond_to?(:values)
      exception.values.each do |value|
        if value.respond_to?(:value) && value.respond_to?(:value=)
          value.value = ObservabilityRedactor.scrub(value.value)
        elsif value.is_a?(Hash)
          value.replace(ObservabilityRedactor.scrub(value))
        end

        stacktrace = value.stacktrace if value.respond_to?(:stacktrace)
        next unless stacktrace&.respond_to?(:frames)

        stacktrace.frames.each do |frame|
          stacktrace_frame_attributes.each do |attribute|
            writer = "#{attribute}="
            next unless frame.respond_to?(attribute) && frame.respond_to?(writer)

            field = frame.public_send(attribute)
            frame.public_send(writer, ObservabilityRedactor.scrub(field)) unless field.nil?
          end
        end
      end
    end
  end

Sentry.init do |config|
  config.environment = Rails.env
  config.send_default_pii = false
  config.before_send =
    lambda do |event, _hint|
      if event.request
        event.request.url = ObservabilityRedactor.scrub(event.request.url) if event.request.url
        event.request.query_string = ObservabilityRedactor::REDACTED if event.request.query_string
        event.request.env = ObservabilityRedactor.scrub(event.request.env) if event.request.env
        event.request.data = ObservabilityRedactor.scrub(event.request.data) if event.request.data
        event.request.headers = ObservabilityRedactor.scrub(event.request.headers) if event.request.headers
        event.request.cookies = ObservabilityRedactor.scrub(event.request.cookies) if event.request.cookies
      end
      event.extra = ObservabilityRedactor.scrub(event.extra) if event.extra
      event.tags = ObservabilityRedactor.scrub(event.tags) if event.tags
      event.user = ObservabilityRedactor.scrub(event.user) if event.user
      if event.respond_to?(:contexts) && event.contexts
        scrubbed_contexts = ObservabilityRedactor.scrub(event.contexts)
        if event.respond_to?(:contexts=)
          event.contexts = scrubbed_contexts
        elsif event.contexts.is_a?(Hash)
          event.contexts.replace(scrubbed_contexts)
        end
      end
      event.message = ObservabilityRedactor.scrub(event.message) if event.respond_to?(:message=) && event.message
      if event.respond_to?(:logentry) && event.logentry
        scrubbed_logentry = ObservabilityRedactor.scrub(event.logentry)
        if event.respond_to?(:logentry=)
          event.logentry = scrubbed_logentry
        elsif event.logentry.is_a?(Hash)
          event.logentry.replace(scrubbed_logentry)
        end
      end
      scrub_exception_interface.call(event.exception) if event.respond_to?(:exception) && event.exception
      event.breadcrumbs&.each do |breadcrumb|
        breadcrumb.data = ObservabilityRedactor.scrub(breadcrumb.data) if breadcrumb.data
        breadcrumb.message = ObservabilityRedactor.scrub(breadcrumb.message) if breadcrumb.message.is_a?(String)
      end
      event
    end
end
