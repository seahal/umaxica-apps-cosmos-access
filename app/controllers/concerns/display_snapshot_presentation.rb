# typed: false
# frozen_string_literal: true

module DisplaySnapshotPresentation
  extend ActiveSupport::Concern

  private

  def with_display_snapshot_presentation
    return yield unless request.format.html?

    directives = response.get_header("Cache-Control").to_s.split(",").map(&:strip)
    response.set_header("Cache-Control", "private, no-store") unless directives.include?("no-store")
    values = display_snapshot_values
    I18n.with_locale(values.fetch("language")) do
      Time.use_zone(values.fetch("timezone")) { yield }
    end
  end

  def display_snapshot_values
    @display_snapshot_values ||= DisplaySnapshotResolver.call(
      snapshot: verified_display_snapshot, query: request.query_parameters,
    )
  end

  def display_snapshot_theme
    display_snapshot_values.fetch("theme")
  end

  def verified_display_snapshot
    token = cookies["__Secure-display-snapshot"]
    return if token.nil?

    realm = display_snapshot_realm.to_s
    return unless %w(app org).include?(realm)

    domain = DisplaySnapshotCodec::DOMAINS.fetch(realm)
    host = request.host
    return unless host.end_with?(".#{domain}") || (Rails.env.local? && host.end_with?(".#{realm}.localhost"))

    DisplaySnapshotCodec.decode(token, realm:, now: Time.current) do |kid|
      BaseRelyingPartyJwksClient.new(surface: realm).public_key_for(kid:)
    end
  rescue DisplaySnapshotCodec::InvalidSnapshot, BaseRelyingPartyJwksClient::JwksUnavailable,
         BaseRelyingPartyJwksClient::InvalidKeySet, BaseRelyingPartyJwksClient::UnknownKid => e
    Rails.logger.warn(JitLogEvent.format("display_snapshot.verification_fallback", reason: e.class.name))
    nil
  end
end
