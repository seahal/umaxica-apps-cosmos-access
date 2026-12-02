# frozen_string_literal: true

module Auth
  module App
    module Social
      class LinkStartsController < ::ApplicationController
        include ::RateLimit

        AUTHENTICATION_MODE = :open
        BROWSER_FLOW_BINDING_KEY = :browser_flow_binding_secret
        FLOW_ID = /\A[A-Za-z0-9_-]{21}\z/

        before_action :protect_link_response
        before_action :verify_link_origin, only: :create

        rate_limit(
          to: RateLimitProfiles.interactive_post_ip.to, within: RateLimitProfiles.interactive_post_ip.within,
          by: -> { request.remote_ip }, store: required_rate_limit_store,
          with: -> { render_rate_limited(retry_after: RateLimitProfiles.interactive_post_ip.retry_after) },
          scope: "auth_app_social_link_start", name: "ip_burst", only: :create,
        )

        rescue_from RateLimit::CounterUnavailable, with: :unavailable

        public

        def show
          flow = requested_flow
          return refuse unless flow

          render :show, layout: false, locals: { flow: }
        end

        def create
          flow = requested_flow
          return refuse unless flow

          browser_binding = session[BROWSER_FLOW_BINDING_KEY]
          unless browser_binding.is_a?(String) && SocialLinkStartMessageValue::REFERENCE_FORMAT.match?(browser_binding)
            browser_binding = session[BROWSER_FLOW_BINDING_KEY] = SecureRandom.urlsafe_base64(32)
          end

          now = Time.current
          challenge = SocialLinkStartMessageValue.issue(
            type: SocialLinkStartMessageValue::CHALLENGE_TYPE, issuer: JumpRtSurface.issuer_origin("AUTH_APP"),
            audience: JumpRtSurface.return_origin("BASE_APP"), issuer_id: JitSecurityJwtRegistry.surface("AUTH_APP").id,
            attributes: flow.merge(
              "challenge_id" => SecureRandom.urlsafe_base64(32),
              "access_browser_digest" => SocialLinkAccessBrowserValue.digest(browser_binding),
            ),
            deadline: now + SocialLinkStartMessageValue::TTL_SECONDS, now:,
          )
          query = { link_challenge: challenge, ri: params[:ri] }.compact.to_query
          redirect_to(
            "#{JumpRtSurface.return_origin("BASE_APP")}/identity/social/preparation?#{query}",
            status: :see_other, allow_other_host: true,
          )
        end

        private

        def requested_flow
          id = params[:flow_id]
          return unless id.is_a?(String) && FLOW_ID.match?(id) && params[:flow_version] == "0"

          { "flow_id" => id, "flow_version" => 0 }
        end

        def protect_link_response
          response.set_header("Cache-Control", "private, no-store")
          response.set_header("Referrer-Policy", "no-referrer")
          request.content_security_policy =
            request.content_security_policy.clone.tap { |policy| policy.script_src(:none) }
          request.content_security_policy_nonce_directives = %w(style-src style-src-elem)
        end

        def verify_link_origin
          head :unprocessable_content unless request.origin == request.base_url && any_authenticity_token_valid?
        end

        def refuse
          render plain: t("sign.app.authentication.operation_unavailable"), status: :bad_request
        end

        def unavailable
          render plain: t("sign.app.authentication.operation_unavailable"), status: :service_unavailable
        end
      end
    end
  end
end
