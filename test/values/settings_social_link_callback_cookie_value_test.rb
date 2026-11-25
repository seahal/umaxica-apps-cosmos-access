# frozen_string_literal: true

require "test_helper"

class SettingsSocialLinkCallbackCookieValueTest < ActiveSupport::TestCase
  test "keeps same-browser tabs independent and rejects another browser or an expired cookie" do
    browser = SecureRandom.urlsafe_base64(32)
    first_state = SecureRandom.hex(24)
    second_state = SecureRandom.hex(24)
    now = Time.current.change(usec: 0)
    first = SettingsSocialLinkCallbackCookieValue.seal(
      state: first_state, browser_binding: browser, context: { "flow" => "first" }, expires_at: now + 60.seconds,
    )
    second = SettingsSocialLinkCallbackCookieValue.seal(
      state: second_state, browser_binding: browser, context: { "flow" => "second" }, expires_at: now + 120.seconds,
    )

    travel_to(now + 59.seconds) do
      assert_equal(
        { "flow" => "second" }, SettingsSocialLinkCallbackCookieValue.open(
          second, state: second_state, browser_binding: browser,
        ),
      )
      assert_equal(
        { "flow" => "first" }, SettingsSocialLinkCallbackCookieValue.open(
          first, state: first_state, browser_binding: browser,
        ),
      )
      assert_nil SettingsSocialLinkCallbackCookieValue.open(first, state: second_state, browser_binding: browser)
      assert_nil SettingsSocialLinkCallbackCookieValue.open(
        first, state: first_state, browser_binding: SecureRandom.urlsafe_base64(32),
      )
      assert_nil SettingsSocialLinkCallbackCookieValue.open(
        "x#{first}", state: first_state, browser_binding: browser,
      )
    end
    [60, 61].each do |seconds|
      travel_to(now + seconds.seconds) do
        assert_nil SettingsSocialLinkCallbackCookieValue.open(first, state: first_state, browser_binding: browser)
      end
    end
  end
end
