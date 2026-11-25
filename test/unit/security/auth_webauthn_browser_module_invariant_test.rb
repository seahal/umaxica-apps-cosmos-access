# typed: false
# frozen_string_literal: true

require "test_helper"

class AuthWebauthnBrowserModuleInvariantTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "Auth views have no inline scripts, event handlers, Importmap or Stimulus hooks" do
    view_paths = Rails.root.glob("app/views/auth/**/*.erb")
    violations = []

    view_paths.each do |path|
      source = File.read(path)
      relative_path = Pathname.new(path).relative_path_from(Rails.root).to_s
      inline_script_tags = source.scan(/<script\b[^>]*>/i).grep_v(/\ssrc\s*=/i)

      violations << "#{relative_path}: inline script" if inline_script_tags.any?
      violations << "#{relative_path}: inline event handler" if source.match?(/\bon[a-z]+\s*=/i)
      violations << "#{relative_path}: Importmap helper" if source.include?("javascript_importmap_tags")
      violations << "#{relative_path}: Stimulus hook" if source.match?(/\bdata-controller=/i)
    end

    assert_empty violations, violations.join(", ")
  end

  test "the WebAuthn entry module is referenced only by Auth views" do
    app_paths = Rails.root.glob("app/**/*.{erb,js,rb}")
    references =
      app_paths.filter_map do |path|
        next unless File.read(path).include?("auth/webauthn/entry")

        Pathname.new(path).relative_path_from(Rails.root).to_s
      end

    assert_not_empty references
    assert_empty references.reject { |path| path.start_with?("app/views/auth/") }
    assert_predicate Rails.root.join("app/assets/javascripts/auth/webauthn/entry.js"), :file?
    assert_not Rails.root.join("app/javascript/controllers/passkey_controller.js").exist?
  end
end
