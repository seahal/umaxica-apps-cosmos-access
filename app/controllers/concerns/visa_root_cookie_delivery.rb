# frozen_string_literal: true

module VisaRootCookieDelivery
  extend ActiveSupport::Concern

  private

  def set_root_cookies!(finalized)
    root = finalized.root_token
    issue_dbsc_registration_header_for(root)
    service = AuthenticationCookieService.new(cookies, request)
    options = service.auth_cookie_options
    cookies[AuthenticationCookieName.access] = options.merge(
      value: finalized.access_token, expires: finalized.access_expires_at,
    )
    cookies[AuthenticationCookieName.refresh] = options.merge(
      value: finalized.refresh_token, expires: root.discard_at,
    )
    cookies.delete(AuthenticationCookieName.dbsc, service.auth_cookie_deletion_options) unless root.binding_method_dbsc?
  end
end
