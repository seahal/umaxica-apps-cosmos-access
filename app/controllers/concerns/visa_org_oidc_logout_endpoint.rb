# typed: false
# frozen_string_literal: true

# Supplies the logout rendering and protocol methods to the realm's authority controllers.
module VisaOrgOidcLogoutEndpoint
  extend ActiveSupport::Concern

  include CommonRedirect
  include ::AuthenticationLogoutable
  include SignOutNotice
  include SignOidcLogout
  include ::RegisteredRpFormTargets

  private

  def oidc_logout_completed_path(ri:, _sot: nil)
    visa_org_oidc_logout_completion_path(ri: ri)
  end

  def sign_out_edit_path(**) = visa_org_oidc_logout_path(**)

  def sign_out_post_path(**options)
    return request.path if options.compact.empty?

    "#{request.path}?#{options.compact.to_query}"
  end

  def sign_out_confirmation_form_path
    visa_org_oidc_logout_confirmation_path(ri: params[:ri])
  end

  # APP and ORG own separate ERB logout pages; this renderer stays on the ORG boundary.
  def render_oidc_end_session_confirmation
    pending = oidc_logout_pending_request
    return refuse_oidc_logout_entry!(:pending_request_missing) unless pending

    # The confirmation redirects directly to the RP's post-logout URI.
    allow_registered_rp_form_targets!(realm: "operator", uri_kind: :post_logout)
    @sign_out_confirmation_form_path = sign_out_confirmation_form_path
    @oidc_logout_confirmation_nonce = pending.confirmation_nonce
    @oidc_logout_cancel_label = oidc_logout_cancel_label
    render "visa/org/oidc/logouts/show", status: :ok
  end

  def render_oidc_logout_completion
    @sign_out_notice = consume_sign_out_notice
    return head(:not_found) unless @sign_out_notice && @sign_out_notice[:face] == sign_surface_name

    render_oidc_signed_out
  end

  def render_oidc_signed_out
    render_oidc_logout_notice(
      title: I18n.t("sign.shared.sign_out.completed_title"),
      description: I18n.t("sign.shared.sign_out.completed_description"),
      status: :ok,
    )
  end

  def render_oidc_rp_logout_indeterminate
    render_oidc_logout_notice(
      title: I18n.t("sign.shared.sign_out.indeterminate_title"),
      description: I18n.t("sign.shared.sign_out.indeterminate_description"),
      status: :service_unavailable,
    )
  end

  def render_oidc_logout_notice(title:, description:, status:)
    @oidc_logout_notice_title = title
    @oidc_logout_notice_description = description
    render "visa/org/oidc/logouts/result", status: status
  end

  def render_oidc_end_session_forbidden
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    response.headers["Expires"] = "0"
    response.headers["Referrer-Policy"] = SignOutNotice::SIGN_OUT_REFERRER_POLICY
    render_oidc_logout_notice(
      title: I18n.t("sign.shared.sign_out.title"),
      description: I18n.t("sign.shared.sign_out.forbidden_description"),
      status: :forbidden,
    )
  end

  def render_oidc_end_session_failure
    return super if request.format.json?

    render_oidc_logout_notice(
      title: I18n.t("sign.shared.sign_out.title"),
      description: I18n.t("sign.shared.sign_out.stale_description"),
      status: :unprocessable_content,
    )
  end
end
