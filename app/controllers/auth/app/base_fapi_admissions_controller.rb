# typed: false
# frozen_string_literal: true

module Auth
  module App
    class BaseFapiAdmissionsController < ::ApplicationController
      include ::BaseFapiAuthAdmission
      include ::AppSignInEndedResponse

      AUTHENTICATION_MODE = :open
      ADMISSION_SURFACE = "app"
      ADMISSION_RESOURCE_TYPE = "client"

      before_action :apply_login_security_headers
      before_action :refuse_speculative_navigation

      rate_limit(
        to: 60,
        within: 1.minute,
        by: -> { request.remote_ip },
        scope: "auth_app_base_fapi_admission",
        name: "base_fapi_admission",
        store: required_rate_limit_store,
        with: -> { render plain: "ログインを最初からやり直してください", status: :too_many_requests },
      )
      ensure_fqdn_gate_first!
      prepend_before_action :apply_default_no_store
      rescue_from RateLimit::CounterUnavailable, with: :render_admission_unavailable

      private

      def admission_sign_in_path = auth_app_sign_in_path

      def render_expired_admission_page(binding)
        return render_invalid unless session[BaseFapiAuthAdmission::SESSION_KEY] == binding.entry_ref

        render_invalid unless render_app_sign_in_expired_if_owned
      end

      def render_expired_admission_on_error
        render_app_sign_in_expired_if_owned
      end
    end
  end
end
