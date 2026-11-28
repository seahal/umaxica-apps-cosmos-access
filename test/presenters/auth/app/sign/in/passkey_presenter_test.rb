# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::PasskeyPresenterTest < ActiveSupport::TestCase
  test "exposes explicit App URLs, ceremony parameters, and identifier feedback" do
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create("HTTP_HOST" => "auth.umaxica.app")
    view_context = controller.view_context
    ceremony = { ceremony: "a" * 64 }
    presenter = Auth::App::Sign::In::PasskeyPresenter.new(
      view_context:, ceremony:, identifier: "person@example.com", identifier_error: true,
      turnstile_site_key: "fixture-site-key", turnstile_action: "signin_passkey", turnstile_cdata: "c" * 64,
    )

    assert_equal view_context.auth_app_sign_in_path, presenter.back_url
    assert_equal view_context.auth_app_sign_in_passkey_options_path(ceremony), presenter.options_url
    assert_equal view_context.auth_app_sign_in_passkey_verification_path(ceremony), presenter.verification_url
    assert_equal view_context.auth_app_sign_cancellation_path, presenter.cancellation_url
    assert_equal ceremony, presenter.cancellation_params
    assert_equal I18n.locale.to_s, presenter.language
    assert_equal "person@example.com", presenter.identifier
    assert_equal I18n.t("sign.app.authentication.passkey.new.pii_label"), presenter.identifier_label
    assert_equal I18n.t("sign.app.authentication.passkey.new.pii_placeholder"), presenter.identifier_placeholder
    assert_equal "fixture-site-key", presenter.turnstile_site_key
    assert_equal "signin_passkey", presenter.turnstile_action
    assert_equal "c" * 64, presenter.turnstile_cdata
    assert_predicate presenter, :identifier_error?
    assert_equal I18n.t("sign.app.authentication.passkey.new.identifier_required"),
                 presenter.identifier_error_message
  end
end
