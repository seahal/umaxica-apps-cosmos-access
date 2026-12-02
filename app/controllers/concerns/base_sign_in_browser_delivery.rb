# frozen_string_literal: true

module BaseSignInBrowserDelivery
  extend ActiveSupport::Concern

  include ::BrowserNavigationRequest
  include ::BaseAdmissionBrowserBinding
  include ::VisaRootCookieDelivery

  public

  def show
    return refuse_browser_delivery unless document_navigation_request? && !speculative_navigation_request?

    locator = request.query_string[/\Areference=([A-Za-z0-9_-]{43})\z/, 1]
    destination = browser_delivery_writer.browser_delivery!(
      locator:, browser_nonce: base_admission_browser_nonce, consume: false,
    )
    policy = request.content_security_policy.clone
    policy.form_action(:self, URI(destination).origin)
    request.content_security_policy = policy
    render(
      template: "visa/shared/base_sign_in_delivery", layout: false,
      locals: { delivery_path: url_for(action: :create, only_path: true), locator: },
    )
  rescue BaseSignInReservationWriter::Refused
    refuse_browser_delivery
  end

  def create
    locator = params.expect(:reference)
    authority, destination = browser_delivery_writer.browser_delivery!(
      locator:, browser_nonce: base_admission_browser_nonce, consume: true,
    )
    reset_session
    set_root_cookies!(authority)
    redirect_to(destination, status: :see_other, allow_other_host: true)
  rescue BaseSignInReservationWriter::Refused
    refuse_browser_delivery
  end

  private

  def set_browser_delivery_headers
    apply_base_browser_continuation_headers!
    response.headers["Referrer-Policy"] = "origin"
    policy = request.content_security_policy.clone
    policy.script_src(:none)
    policy.base_uri(:none)
    policy.form_action(:self)
    request.content_security_policy = policy
  end

  def refuse_browser_delivery
    render plain: t("visa.oidc_result.delivery_unavailable"), status: :forbidden
  end

  def browser_delivery_writer
    BaseSignInReservationWriter.new(realm: self.class.base_admission_surface_name)
  end
end
