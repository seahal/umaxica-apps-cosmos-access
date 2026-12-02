# typed: false
# frozen_string_literal: true

module DbscHeaderParser
  # RFC 9651 sf-string and bare parameter values. Unknown parameters are validated
  # and discarded; neither list members nor trailing input are part of this field.
  STRING = /"(?:[\x20-\x21\x23-\x5b\x5d-\x7e]|\\["\\])*"/.freeze
  PARAMETER_VALUE = %r{
    (?:#{STRING}|-?[0-9]{1,12}\.[0-9]{1,3}|-?[0-9]{1,15}|\?[01]|@-?[0-9]{1,15}|
    :[A-Za-z0-9+/=]*:|%"(?:[\x20-\x21\x23-\x24\x26-\x7e]|%[0-9A-Fa-f]{2})*"|
    [A-Za-z*][A-Za-z0-9!\#$%&'*+\-.^_`|~:/]*)
  }x.freeze
  FIELD = /\A[ \t]*(?<string>#{STRING})(?:; *[a-z*][a-z0-9_.*-]*(?:=#{PARAMETER_VALUE})?)*[ \t]*\z/.freeze
  # Chromium 155+ sends these two fields without sf-string quotes. The bare forms are limited to the
  # exact value shapes Visa accepts: a compact JWS and the identifier DbscRegistrationService issues.
  BARE_COMPACT_JWS = /\A[ \t]*(?<value>[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)[ \t]*\z/.freeze
  BARE_SESSION_ID = /\A[ \t]*(?<value>[A-Za-z0-9_-]{32})[ \t]*\z/.freeze
  private_constant :STRING, :PARAMETER_VALUE, :FIELD, :BARE_COMPACT_JWS, :BARE_SESSION_ID

  module_function

  def string_value(value)
    return unless value.is_a?(String) && value.valid_encoding? && value.ascii_only?

    match = FIELD.match(value)
    return unless match

    match[:string][1...-1].gsub(/\\(["\\])/, '\1')
  end

  def proof_value(value)
    string_value(value) || bare_value(value, BARE_COMPACT_JWS)
  end

  def session_id_value(value)
    string_value(value) || bare_value(value, BARE_SESSION_ID)
  end

  def bare_value(value, pattern)
    return unless value.is_a?(String) && value.valid_encoding? && value.ascii_only?

    pattern.match(value)&.[](:value)
  end
  private_class_method :bare_value
end
