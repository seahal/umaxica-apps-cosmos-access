# frozen_string_literal: true

module BrowserCeremonyHistoryHelper
  public

  def auth_ceremony_history(surface = :app, provider_script_sources: [])
    endpoint = (surface == :app) ? auth_app_sign_in_path : auth_org_sign_in_path
    snapshot = BrowserCeremonyHistoryValue.auth(surface:, session:, cookies:)
    policy = request.content_security_policy.clone
    policy.script_src(:self, *provider_script_sources)
    request.content_security_policy = policy
    request.content_security_policy_nonce_directives = %w(style-src style-src-elem)
    refusal = t("sign.app.authentication.operation_unavailable")
    render "auth/shared/browser_ceremony_history_guard", endpoint:, snapshot:, refusal:
  end

  def render_ceremony_history_guard(endpoint:, snapshot:, reference: nil, refusal: nil)
    nonce = content_security_policy_nonce
    policy = request.content_security_policy.clone
    sources = Array(policy.directives["script-src"]).excluding("'none'")
    policy.script_src(*(sources | ["'nonce-#{nonce}'"]))
    request.content_security_policy = policy
    refusal ||= t("sign.app.authentication.operation_unavailable")
    render "shared/browser_ceremony_history_guard", endpoint:, snapshot:, reference:, refusal:
  end
end
