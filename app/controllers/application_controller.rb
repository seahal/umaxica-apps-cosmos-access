# typed: false
# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include ::DisplaySnapshotPresentation

  AUTHENTICATION_MODE = :deny_all

  # Repository-wide CSRF baseline: Rails 8.2 Fetch Metadata verification with a fallback to the
  # legacy authenticity token for clients that omit Sec-Fetch-Site. `with: :exception` is stated
  # explicitly so a failed check always raises rather than depending on the framework default,
  # which would otherwise make the failure mode a silent consequence of `config.load_defaults`.
  # Every surface root controller repeats this declaration; keep them consistent.
  protect_from_forgery using: :header_or_legacy_token, with: :exception

  around_action :with_display_snapshot_presentation, if: :auth_display_snapshot_page?
  helper_method :display_snapshot_theme, :display_snapshot_dark_media

  private

  def auth_display_snapshot_page?
    request.format.html? && !auth_display_snapshot_realm.nil?
  end

  def display_snapshot_realm
    auth_display_snapshot_realm
  end

  def auth_display_snapshot_realm
    hosts = Rails.configuration.x.boot_config.fetch(:hosts)
    host = request.host
    return :app if host == hosts.auth_service.host || (Rails.env.local? && host == "auth.app.localhost")
    return :org if host == hosts.auth_staff.host || (Rails.env.local? && host == "auth.org.localhost")

    nil
  end

  def display_snapshot_dark_media
    case display_snapshot_theme
    when "dark" then "all"
    when "light" then "not all"
    when "system" then "(prefers-color-scheme: dark)"
    else raise ArgumentError, "unsupported display snapshot theme"
    end
  end

  def cross_host_redirect_allowed?
    true
  end
end
