# typed: false
# frozen_string_literal: true

require "test_helper"

class StylesheetTagsTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  APPLICATION_LAYOUTS = {
    "app/views/layouts/visa/app/application.html.erb" => "entrypoints/application",
    "app/views/layouts/visa/org/application.html.erb" => "entrypoints/application",
  }.freeze

  FORBIDDEN_TAILWIND_FRAGMENTS = %w(
    bg-
    border-
    flex
    font-
    gap-
    inset-
    justify-
    min-h-screen
    opacity-
    p-
    rounded
    shadow
    space-
    text-
    hover:
  ).freeze

  test "Visa application layouts use ERB and Propshaft" do
    APPLICATION_LAYOUTS.each_key do |path|
      contents = Rails.root.join(path).read

      assert_includes contents, "stylesheet_link_tag", "missing Propshaft stylesheet in #{path}"

      assert_includes contents, "<meta charset=\"utf-8\">", "missing charset meta tag in #{path}"
      assert_includes contents, "display_meta_tags", "missing title metadata helper in #{path}"
      assert_not_includes contents, "content_for", "layout #{path} must not use content_for"
      assert_not_includes contents, "yield :head", "layout #{path} must not use named head yields"
      assert_not_includes contents, "yield :nav_links", "layout #{path} must not use named nav yields"
      assert_not_includes contents, "yield :root_link", "layout #{path} must not use named root yields"
      assert_not_includes contents, "yield :footer_links", "layout #{path} must not use named footer yields"
      assert_not_includes contents, "t(..., default:", "layout #{path} must not use i18n defaults"
      assert_not_includes contents, "surface =", "layout #{path} must not define a surface variable"
      assert_not_includes contents, "tld =", "layout #{path} must not define a tld variable"
      assert_no_match(
        /\b\w+_path\s*=\s*/,
        contents,
        "layout #{path} must not precompute route helpers",
      )
      assert_no_match(
        /class="[^"]*(?:#{FORBIDDEN_TAILWIND_FRAGMENTS.join("|")})[^"]*"/,
        contents,
        "layout #{path} must not carry Tailwind utility classes",
      )
    end
  end

  test "every Visa application layout loads the Propshaft baseline stylesheet and it resolves" do
    APPLICATION_LAYOUTS.each_key do |path|
      contents = Rails.root.join(path).read

      assert_includes contents, 'stylesheet_link_tag "application"',
                      "#{path} must load the Propshaft baseline stylesheet"
    end

    # app/assets/stylesheets/application.css has been deleted and re-added several times during the
    # frontend-stack churn. Every layout above raises Propshaft::MissingAssetError without it -- that
    # is the reported failure on Warp::App::Sign::Outs#edit. Pin the file and its resolution.
    assert_predicate Rails.root.join("app/assets/stylesheets/application.css"), :file?,
                     "the Propshaft baseline stylesheet every Visa layout links must exist"
    assert Rails.application.assets.load_path.find("application.css"),
           %(Propshaft must resolve application.css for stylesheet_link_tag "application")
  end
end
