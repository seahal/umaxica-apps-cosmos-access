# typed: false
# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

Rails.application.configure do
  boot_config = Rails.configuration.x.boot_config
  config.content_security_policy do |policy|
    # The jump gateway is the first-party redirect broker that validates signed `rt`
    # tokens. Sign-flow form submissions (e.g. the sign-up birthdate requirement) finalize
    # by redirecting cross-host through it. Without this origin, `form-action` blocks that
    # redirect and the form navigation silently stalls on the submitting page.
    jump_form_hosts = [boot_config.fetch(:jump).origin.to_s]

    policy.default_src(:none)
    policy.base_uri(:none)
    # connect-src is the directive that decides where injected or compromised
    # script can send data. A bare `:https` emits the `https:` scheme source,
    # which permits every HTTPS origin on the internet and removes CSP's value
    # as an exfiltration control. `ws:` additionally permitted a plaintext
    # scheme on an HTTPS-only application.
    #
    # Auth's external browser modules target same-origin endpoints supplied through data attributes;
    # the only cross-origin browser request is Cloudflare Turnstile, which is already trusted in
    # script-src and frame-src. The app defines no ActionCable channels and no browser WebSocket
    # client, so no ws/wss source is needed.
    connect_sources = [:self, "https://challenges.cloudflare.com"]

    policy.connect_src(*connect_sources)

    policy.font_src(:self)
    policy.form_action(
      :self,
      "https://accounts.google.com",
      "https://appleid.apple.com",
      # The org-surface Microsoft Entra ID ceremony starts as a browser-posted form to the
      # same-origin OmniAuth request phase (/social/entra), which answers with a redirect to
      # login.microsoftonline.com. Firefox applies form-action across that redirect, the same way
      # it does for the Auth-to-Base handoff, so the Entra authorize origin has to be named here
      # or staff sign-in stalls on the submitting page. Google and Apple are listed above for the
      # identical reason. See lib/omniauth/strategies/umaxica_entra.rb and
      # adr/org-entra-id-sign-in-boundary.md.
      "https://login.microsoftonline.com",
      *jump_form_hosts,
    )
    policy.frame_ancestors(:none)
    policy.frame_src(:self, "https://challenges.cloudflare.com")
    policy.img_src(:self, :data)
    policy.manifest_src(:none)
    policy.media_src(:none)
    policy.object_src(:none)
    policy.script_src(:self, :strict_dynamic, "https://challenges.cloudflare.com")

    # You may need to enable this in production as well depending on your setup.
    #    policy.script_src *policy.script_src, :blob if Rails.env.test?

    asset_origin =
      begin
        raw_asset_host = config.asset_host.to_s.strip
        if raw_asset_host.present?
          uri = URI.parse(raw_asset_host.include?("://") ? raw_asset_host : "https://#{raw_asset_host}")
          if uri.host.present?
            port = (uri.port && [80, 443].exclude?(uri.port)) ? ":#{uri.port}" : ""
            "#{uri.scheme}://#{uri.host}#{port}"
          end
        end
      rescue URI::InvalidURIError
        nil
      end
    style_sources = [:self, *([asset_origin] if asset_origin.present?)]

    policy.style_src(*style_sources)
    policy.style_src_elem(*style_sources)
    policy.worker_src(:none)

    # Wire violation reports to the existing same-origin endpoint (one per surface).
    # The path is a fixed external contract (browsers cache report-uri); do not rename.
    # Endpoint: resource :csp_violation_report, path: "csp-violation-report" (see config/routes/*).
    policy.report_uri("/csp-violation-report")
  end

  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w(script-src style-src style-src-elem)
  config.content_security_policy_nonce_auto = true
  config.content_security_policy_report_only = false
end
