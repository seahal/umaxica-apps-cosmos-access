# frozen_string_literal: true

require "test_helper"

class Auth::App::Sign::In::SecretPresenterTest < ActiveSupport::TestCase
  test "exposes Secret sign-in URLs and carries the ceremony parameters" do
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create("HTTP_HOST" => "auth.umaxica.app")
    view_context = controller.view_context
    ceremony = { ceremony: "a" * 64 }
    presenter = Auth::App::Sign::In::SecretPresenter.new(
      view_context:, ceremony:, error: false, turnstile_action: "signin_secret",
      turnstile_site_key: "site-key", turnstile_cdata: "cdata",
    )

    assert_equal view_context.auth_app_sign_in_path, presenter.back_path
    assert_equal view_context.auth_app_sign_in_secret_path(ceremony), presenter.form_path
    assert_equal view_context.auth_app_sign_cancellation_path, presenter.cancel_path
    assert_equal ceremony, presenter.cancel_params
    assert_not presenter.error?
  end

  test "exposes localized copy and the Secret form input constraints" do
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create("HTTP_HOST" => "auth.umaxica.app")
    presenter = Auth::App::Sign::In::SecretPresenter.new(
      view_context: controller.view_context, ceremony: {}, error: false, turnstile_action: "signin_secret",
      turnstile_site_key: "site-key", turnstile_cdata: "cdata",
    )

    assert_equal I18n.locale.to_s, presenter.language
    assert_equal I18n.t("sign.app.authentication.secret.new.page_title"), presenter.page_title
    assert_equal I18n.t("sign.app.authentication.secret.identifier_label"), presenter.identifier_label
    assert_equal I18n.t("sign.app.authentication.secret.label"), presenter.secret_label
    assert_equal I18n.t("sign.app.authentication.secret.submit"), presenter.submit_label
    assert_equal 320, presenter.identifier_maxlength
    assert_equal 32, presenter.secret_maxlength
    assert_equal "username", presenter.identifier_autocomplete
    assert_equal "one-time-code", presenter.secret_autocomplete
  end

  test "exposes the error state and visible Turnstile settings" do
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create("HTTP_HOST" => "auth.umaxica.app")
    presenter = Auth::App::Sign::In::SecretPresenter.new(
      view_context: controller.view_context, ceremony: {}, error: true, turnstile_action: "signin_secret",
      turnstile_site_key: "public-site-key", turnstile_cdata: "authorization-digest",
    )

    assert_predicate presenter, :error?
    assert_equal I18n.t("sign.app.authentication.secret.create.invalid"), presenter.error_message
    assert_equal "signin_secret", presenter.turnstile_action
    assert_equal "public-site-key", presenter.turnstile_site_key
    assert_equal "authorization-digest", presenter.turnstile_cdata
    assert_equal I18n.t("sign.app.registration.email.create.turnstile_validation_failed"),
                 presenter.turnstile_validation_failed_message
  end
end
