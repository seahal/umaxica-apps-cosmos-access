# frozen_string_literal: true

require "test_helper"

class AuthAppSignMethodAvailabilityTest < ActionView::TestCase
  # ApplicationController exposes these through helper_method; a template rendered without that
  # controller needs them from the test case. The resolver's default display snapshot is used.
  helper do
    def display_snapshot_theme = DisplaySnapshotResolver.call(snapshot: nil, query: {}).fetch("theme")

    # ApplicationController#display_snapshot_dark_media for the default "system" theme.
    def display_snapshot_dark_media = "(prefers-color-scheme: dark)"
  end
  {
    "ins" => [:sign_in_available_app, %w(passkey email secret), "session", "sign_up"],
    "ups" => [:sign_up_available_app, %w(email telephone), "registration", "sign_in"],
  }.each do |view, (flag, methods, social_entry, other_flow)|
    test "#{view} hides stopped methods but keeps the other flow reachable" do
      Flipper.disable(flag)
      render template: "auth/app/sign/#{view}/show"

      methods.each do |method|
        assert_not_includes rendered, "/sign/#{(view == "ins") ? "in" : "up"}/#{method}/new"
      end
      assert_not_includes rendered, "/social/google/#{social_entry}"
      assert_not_includes rendered, "/social/apple/#{social_entry}"
      assert_select 'form[action="/sign/toggle"][method="post"]' do
        assert_select 'input[name="to"][value=?]', other_flow
      end
    ensure
      Flipper.enable(flag)
    end

    test "#{view} hides a stopped Google provider independently of Apple" do
      Flipper.disable(:social_ceremony_app_google)
      render template: "auth/app/sign/#{view}/show"

      assert_not_includes rendered, "/social/google/#{social_entry}"
      assert_includes rendered, "/social/apple/#{social_entry}"
    ensure
      Flipper.enable(:social_ceremony_app_google)
    end
  end

  {
    "ins" => "session",
    "ups" => "registration",
  }.each do |view, social_entry|
    test "#{view} renders matching branded social buttons with POST forms" do
      Flipper.enable(:social_ceremony_app_google)
      Flipper.enable(:social_ceremony_app_apple)
      render template: "auth/app/sign/#{view}/show"

      assert_select "form[action*='/social/google/#{social_entry}'][method='post']" do
        assert_select "button.social-google", count: 1
      end
      assert_select "form[action*='/social/apple/#{social_entry}'][method='post']" do
        assert_select "button.social-apple", count: 1
      end
      case view
      when "ins"
        assert_select "button.social-google > span", text: I18n.t("sign.app.authentication.new.links.google")
        assert_select "button.social-apple > span", text: I18n.t("sign.app.authentication.new.links.apple")
      when "ups"
        assert_select "button.social-google > span", text: I18n.t("sign.app.registration.new.social.buttons.google")
        assert_select "button.social-apple > span", text: I18n.t("sign.app.registration.new.social.buttons.apple")
      end

      assert_select "button.social-google source[media][srcset='/images/social/google_g_dark.svg']"
      assert_select "button.social-google img[alt=''][width='40'][height='40']"
      assert_select "button.social-apple source[media][srcset='/images/social/apple_logo_black.svg']"
      assert_select "button.social-apple img[alt=''][width='31'][height='44']"
    ensure
      Flipper.enable(:social_ceremony_app_google)
      Flipper.enable(:social_ceremony_app_apple)
    end
  end

  test "shared social button styles keep equal dimensions and theme colours" do
    render template: "auth/app/sign/ins/show"

    button_css = rendered[/\.auth-app-social button \{([^}]*)\}/m, 1]
    google_css = rendered[/\.social-google \{([^}]*)\}/m, 1]
    apple_css = rendered[/\.social-apple \{([^}]*)\}/m, 1]
    apple_image_css = rendered[/\.social-apple img \{([^}]*)\}/m, 1]

    assert button_css
    assert google_css
    assert apple_css
    assert apple_image_css
    assert_includes button_css, "width: 100%"
    assert_includes button_css, "height: 48px"
    # The shared 10px --auth-radius (docs/reference/third-party-sign-in-button-requirements.md).
    assert_includes button_css, "border-radius: var(--auth-radius)"
    assert_includes rendered, "--auth-radius: 10px"
    assert_includes button_css, "align-items: center"
    assert_includes button_css, "justify-content: center"
    assert_includes button_css, "font-size: 20px"
    assert_includes button_css, "font-weight: 500"
    assert_includes google_css, "gap: 10px"
    assert_includes google_css, "border: 1px solid #747775"
    assert_includes google_css, "background: #ffffff"
    assert_includes google_css, "color: #1f1f1f"
    assert_includes apple_css, "gap: 1.5px"
    assert_includes apple_css, "padding: 0 8%"
    assert_includes apple_css, "background: #000000"
    assert_includes apple_css, "color: #ffffff"
    assert_includes apple_image_css, "width: auto"
    assert_includes apple_image_css, "height: 100%"
    assert_includes rendered, ".social-google { border-color: #8e918f; background: #131314; color: #e3e3e3; }"
    assert_includes rendered, ".social-apple { background: #ffffff; color: #000000; }"
  end
end
