# typed: false
# frozen_string_literal: true

# Auth passkey controllers explicitly register these HTTP-boundary callbacks.
# Rails forgery protection verifies Fetch Metadata and Origin first; this concern
# additionally requires a valid Rails authenticity token on ceremony requests.
module AuthPasskeyBrowserRequestSecurity
  private

  def require_auth_passkey_authenticity_token!
    return unless protect_against_forgery?
    return if any_authenticity_token_valid?

    handle_unverified_request
  end

  def apply_auth_passkey_script_free_policy
    preserve_auth_style_nonce_only
    policy = request.content_security_policy.clone
    policy.script_src(:none)
    request.content_security_policy = policy
  end

  def allow_auth_passkey_module_script
    preserve_auth_style_nonce_only
    policy = request.content_security_policy.clone
    policy.script_src(:self)
    request.content_security_policy = policy
  end

  def preserve_auth_style_nonce_only
    # The history guard has an inline style nonce. Its external script uses same-origin CSP.
    request.content_security_policy_nonce_directives = %w(style-src style-src-elem)
  end
end
