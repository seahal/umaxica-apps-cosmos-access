# typed: false
# frozen_string_literal: true

module DisplaySnapshotResolver
  REGIONAL_DEFAULTS = {
    "jp" => { "language" => "ja", "date_format" => "iso", "time_format" => "24", "currency" => "jpy" }.freeze,
    "us" => { "language" => "en", "date_format" => "us", "time_format" => "12", "currency" => "usd" }.freeze,
  }.freeze
  DEFAULTS = {
    "theme" => "system",
    "timezone" => "Asia/Tokyo",
    "density" => "standard",
    "motion" => "standard",
    "page_size" => "infinity",
    "screen" => "standard",
  }.freeze
  THEMES = { "li" => "light", "dr" => "dark", "sy" => "system" }.freeze

  module_function

  # The snapshot has already passed signature, realm, expiry and field validation.
  def call(snapshot:, query:)
    saved = snapshot || {}
    region = normalized_choice(query["ri"], "region") || saved.fetch("region", "jp")
    DEFAULTS.merge(REGIONAL_DEFAULTS.fetch(region)).merge(saved).merge(
      {
        "region" => region,
        "language" => normalized_choice(query["lx"], "language"),
        "theme" => theme_override(query["ct"]),
        "timezone" => timezone_override(query["tz"]),
      }.compact,
    )
  end

  def normalized_choice(value, field)
    return unless value.is_a?(String)

    DisplaySnapshotCodec::VALUES.fetch(field).find { |option| option.casecmp?(value) }
  end

  def theme_override(value)
    return unless value.is_a?(String)

    THEMES[value.downcase] || normalized_choice(value, "theme")
  end

  def timezone_override(value)
    return unless value.is_a?(String)
    return "Etc/UTC" if value.casecmp?("utc")

    normalized_choice(value, "timezone")
  end

  private_class_method :normalized_choice, :theme_override, :timezone_override
end
