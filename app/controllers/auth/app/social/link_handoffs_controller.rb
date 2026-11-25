# frozen_string_literal: true

module Auth
  module App
    module Social
      class LinkHandoffsController < ::ApplicationController
        AUTHENTICATION_MODE = :open

        before_action :protect_link_response
        before_action :verify_link_origin, only: :create

        rescue_from SocialLinkHandoffEnvelopeValue::Invalid, SocialLinkStartMessageValue::Invalid, with: :refuse
        rescue_from SocialLinkHandoffVerifier::Unavailable, with: :unavailable

        public

        def show
          envelope = params[:link_handoff]
          SocialLinkHandoffVerifier.call(
            envelope:, browser_binding: session[LinkStartsController::BROWSER_FLOW_BINDING_KEY],
          )
          render :show, layout: false, locals: { envelope: }
        end

        def create
          unavailable
        end

        private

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
