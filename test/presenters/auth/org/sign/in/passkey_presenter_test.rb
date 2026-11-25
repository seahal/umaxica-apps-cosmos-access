# frozen_string_literal: true

require "test_helper"

class Auth::Org::Sign::In::PasskeyPresenterTest < ActiveSupport::TestCase
  test "exposes Org passkey URLs and surface-specific copy without an identifier" do
    controller = ApplicationController.new
    controller.request = ActionDispatch::TestRequest.create("HTTP_HOST" => "staff.auth.umaxica.app")
    view_context = controller.view_context
    presenter = Auth::Org::Sign::In::PasskeyPresenter.new(view_context:, ceremony: {})

    assert_equal view_context.auth_org_sign_in_path, presenter.back_url
    assert_equal view_context.auth_org_sign_in_passkey_options_path, presenter.options_url
    assert_equal view_context.auth_org_sign_in_passkey_verification_path, presenter.verification_url
    assert_equal view_context.auth_org_sign_cancellation_path, presenter.cancellation_url
    assert_equal I18n.locale.to_s, presenter.language
    assert_equal I18n.t("sign.org.authentication.passkey.new.page_title"), presenter.page_title
    assert_equal I18n.t("sign.org.authentication.passkey.new.description"), presenter.description
    assert_equal I18n.t("sign.org.authentication.passkey.new.submit"), presenter.submit_label
    assert_not_respond_to presenter, :identifier
  end
end
