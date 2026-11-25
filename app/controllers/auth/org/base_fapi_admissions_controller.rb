# typed: false
# frozen_string_literal: true

module Auth
  module Org
    class BaseFapiAdmissionsController < ::ApplicationController
      include ::BaseFapiAuthAdmission

      AUTHENTICATION_MODE = :open
      ADMISSION_SURFACE = "org"
      ADMISSION_RESOURCE_TYPE = "operator"

      before_action :apply_login_security_headers
      before_action :refuse_speculative_navigation

      rate_limit(
        to: 60,
        within: 1.minute,
        by: -> { request.remote_ip },
        scope: "auth_org_base_fapi_admission",
        name: "base_fapi_admission",
        store: required_rate_limit_store,
        with: -> { render plain: "ログインを最初からやり直してください", status: :too_many_requests },
      )
      ensure_fqdn_gate_first!
      prepend_before_action :apply_default_no_store
      rescue_from RateLimit::CounterUnavailable, with: :render_admission_unavailable

      private

      def admission_sign_in_path = auth_org_sign_in_path
    end
  end
end
