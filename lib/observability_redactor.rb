# frozen_string_literal: true

require "uri"

module ObservabilityRedactor
  module_function

  REDACTED = "[FILTERED]"
  WEBAUTHN_FIELD_PATTERN = /
    \A(?:
      assertion(?:_?json)?|credential(?:_?id)?|raw_?id|client_?data_?json|
      authenticator_?data|signature|user_?handle|attestation(?:_?(?:object|json))?
    )\z
  /ix.freeze
  SENSITIVE_KEY_PATTERN =
    /
      \A
      (?:.*)
      (?:
        email|uid|token|rt|jwt|authorization|cookie|set-cookie|session(?:_id)?|
        code|state|nonce|verifier|challenge|dpop|otp|totp|hotp|password|secret|
        private_key|client_secret|sign_up_flow_ref|
        refresh_token|access_token|id_token|query_string|request_uri|original_url|
        url|redirect_uri|return_to|return_url
      )
      (?:.*)
      \z
    /ix.freeze
  SENSITIVE_HEADER_KEYS = %w(
    authorization cookie set_cookie x_csrf_token x_request_id x_forwarded_for
    dpop dpop_proof
  ).freeze
  # Keys whose values are a fixed internal vocabulary, although their names match the pattern above.
  NON_SENSITIVE_KEYS = %w(
    event_uuid reason_code error_code state_before state_after authentication_state
  ).freeze
  SENSITIVE_STRING_PATTERNS = [
    /\bBearer\s+[a-z0-9._~+\-\/=]+/i,
    /\beyJ[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\b/,
    /\b(?:
      access_token|refresh_token|id_token|token|secret|password|otp|totp|recovery_code|
      code|state|nonce|verifier|challenge|client_secret|authorization|cookie|dpop
    )\s*[:=]\s*[^\s,;]+/ix,
  ].freeze
  ABSOLUTE_URL_PATTERN = %r{https?://[^\s"'<>]+}i.freeze
  RELATIVE_URL_WITH_SUFFIX_PATTERN = %r{(?<![[:alnum:]])/[^\s"'<>]*[?#][^\s"'<>]*}.freeze
  SAFE_OBSERVABILITY_KEY_PATTERN = /
    \A
    (?:.*_)?
    (?:digest(?:12)?|length|parts)
    \z
  /ix.freeze

  def scrub(value)
    case value
    when Hash
      credential = webauthn_credential_payload?(value)
      value.each_with_object({}) do |(key, inner), result|
        result[key] = (credential && key.to_s == "id") ? REDACTED : scrub_entry(key, inner)
      end
    when Array
      value.map { |inner| scrub(inner) }
    when String
      scrub_string(value)
    else
      value
    end
  end

  def webauthn_credential_payload?(value)
    value.is_a?(Hash) && (value["type"] || value[:type]) == "public-key"
  end

  def scrub_entry(key, value)
    if url_like_key?(key)
      scrub_url(value)
    elsif sensitive_key?(key)
      REDACTED
    else
      scrub(value)
    end
  end

  def sensitive_key?(key)
    normalized = key.to_s.tr("-", "_").downcase
    normalized_header = normalized.delete_prefix("http_")
    return true if normalized == "ceremony"
    return false if NON_SENSITIVE_KEYS.include?(normalized)
    return false if SAFE_OBSERVABILITY_KEY_PATTERN.match?(normalized)

    SENSITIVE_KEY_PATTERN.match?(normalized) || WEBAUTHN_FIELD_PATTERN.match?(normalized) ||
      SENSITIVE_HEADER_KEYS.include?(normalized_header)
  end

  def url_like_key?(key)
    %w(url uri request_uri original_url redirect_uri return_to return_url).include?(key.to_s.downcase)
  end

  def scrub_url(value)
    return REDACTED if value.nil?

    uri = URI.parse(value.to_s)
    return REDACTED unless uri.is_a?(URI::HTTP)

    port = uri.port
    default_port = (uri.scheme == "https") ? 443 : 80
    host = uri.host.to_s.downcase
    base = "#{uri.scheme.downcase}://#{host}"
    base += ":#{port}" if port && port != default_port
    base += scrub_path(uri.path.to_s.presence || "/")
    base
  rescue URI::InvalidURIError
    REDACTED
  end

  def scrub_path(path)
    return nil if path.nil?

    path_only = path.to_s.split(/[?#]/, 2).first || ""
    # Stale confirmation URLs can still reach diagnostics after the route is retired.
    path_only.sub(
      %r{\A(/(?:ceremony|ceremony_bindings)/)[^/?#]+(/confirmation)(?=\z|[/?#])},
      '\\1[FILTERED]\\2',
    )
  end

  def scrub_string(value)
    scrubbed = value.gsub(ABSOLUTE_URL_PATTERN) { |url| scrub_url(url) }
    scrubbed = scrubbed.gsub(RELATIVE_URL_WITH_SUFFIX_PATTERN) { |url| scrub_path(url) }

    SENSITIVE_STRING_PATTERNS.reduce(scrubbed) do |result, pattern|
      result.gsub(pattern, REDACTED)
    end
  end

  private_class_method :scrub_entry, :url_like_key?, :scrub_string
end
