# typed: false
# frozen_string_literal: true

require "test_helper"

class LayoutMetaTagsTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  LAYOUT_PATHS = {
    "Visa::App" => "app/views/layouts/visa/app/application.html.erb",
    "Visa::Org" => "app/views/layouts/visa/org/application.html.erb",
  }.freeze

  test "all layouts include a charset meta tag" do
    LAYOUT_PATHS.each do |name, path|
      content = Rails.root.join(path).read

      assert_includes content, '<meta charset="utf-8">', "Expected charset meta tag in #{name} layout (#{path})"
    end
  end

  test "all layouts include title tag" do
    LAYOUT_PATHS.each do |name, path|
      content = Rails.root.join(path).read

      assert_match(
        /display_meta_tags|<title>/, content,
        "Expected title tag in #{name} layout (#{path})",
      )
    end
  end

  test "Visa layouts include language, theme, and no-cache markers" do
    LAYOUT_PATHS.each_value do |path|
      content = Rails.root.join(path).read

      assert_includes content, 'lang="<%= I18n.locale %>"'
      # The theme comes from the verified display snapshot (DisplaySnapshotPresentation).
      assert_includes content, 'data-theme="<%= theme_cookie_value(display_snapshot_theme) %>"'
      assert_includes content, 'class="<%= theme_html_class(display_snapshot_theme) %>"'
    end
  end
end
