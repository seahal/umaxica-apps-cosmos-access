# typed: false
# frozen_string_literal: true

# Supplies the logout rendering and protocol methods to the realm's authority controllers.
module VisaAppOidcLogoutEndpoint
  extend ActiveSupport::Concern

  include CommonRedirect
  include ::AuthenticationLogoutable
  include SignOutNotice
  include SignOidcLogout
  include ::RegisteredRpFormTargets

  private

  def oidc_logout_completed_path(ri:, _sot: nil)
    visa_app_oidc_logout_completion_path(ri: ri)
  end

  def sign_out_edit_path(**) = visa_app_oidc_logout_path(**)

  def sign_out_post_path(**options)
    return request.path if options.compact.empty?

    "#{request.path}?#{options.compact.to_query}"
  end

  def sign_out_confirmation_form_path
    visa_app_oidc_logout_confirmation_path(ri: params[:ri])
  end

  # APP owns its ERB logout confirmation page and registered RP redirect target through this controller.
  def render_oidc_end_session_confirmation
    return refuse_oidc_logout_entry!(:unusable_device) unless sign_out_active_context_present?

    # The confirmation answers with a redirect through Jump to the RP's post-logout URI.
    allow_registered_rp_form_targets!(realm: "client", uri_kind: :post_logout)
    @sign_out_confirmation_form_path = sign_out_confirmation_form_path
    @oidc_logout_cancel_label = oidc_logout_cancel_label
    render "visa/app/oidc/logouts/show", status: :ok
  end

  def render_oidc_logout_completion
    @sign_out_notice = consume_sign_out_notice
    return head(:not_found) unless @sign_out_notice && @sign_out_notice[:face] == sign_surface_name

    render_oidc_signed_out
  end

  def render_oidc_signed_out
    render plain: t("sign.shared.sign_out.completed_description"), status: :ok
  end

  def render_oidc_rp_logout_indeterminate
    render plain: t("sign.shared.sign_out.indeterminate_description"), status: :service_unavailable
  end

  def render_oidc_logout_notice(title:, description:, status:)
    render plain: description, status: status
  end
end
