# typed: false
# frozen_string_literal: true

module BasePushedAuthorizationNavigation
  extend ActiveSupport::Concern

  include BrowserNavigationRequest
  include BaseAdmissionBrowserBinding

  private

  def start_pushed_authorization
    query = par_navigation_query(%w(client_id request_uri), optional: %w(response_type scope redirect_uri))
    return refuse_pushed_authorization unless query

    query_copies = query.except("client_id", "request_uri")

    nonce = base_admission_browser_nonce
    return start_pushed_authorization_bootstrap(query, query_copies) unless nonce

    location =
      BasePushedAuthorizationConsumer.new(
        request_uri: query.fetch("request_uri"), client_id: query.fetch("client_id"), browser_nonce: nonce,
        query_copies:,
        realm: authorization_surface, step_up_session: -> { current_session },
      ).call do |transaction, browser_nonce, entry_intent|
        pushed_auth_location(transaction, browser_nonce, entry_intent)
      end
    redirect_to(location, status: :see_other, allow_other_host: true)
  rescue BaseVisaCookieBootstrap::Refused, BasePushedAuthorizationConsumer::Refused,
         BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound,
         ::BaseFapiSilentAuthorization::Refused, OidcAuthorizationCodeIssuance::LifetimeExhausted
    refuse_pushed_authorization
  end

  def complete_pushed_authorization_bootstrap
    return refuse_pushed_authorization unless par_navigation_query(%w(ticket))

    location =
      BaseVisaCookieBootstrap.complete!(
        ticket: params[:ticket], browser_nonce: base_admission_browser_nonce, realm: authorization_surface,
        step_up_session: -> { current_session },
      ) do |transaction, nonce, entry_intent|
        pushed_auth_location(transaction, nonce, entry_intent)
      end
    redirect_to(location, status: :see_other, allow_other_host: true)
  rescue BaseVisaCookieBootstrap::Refused, BasePushedAuthorizationConsumer::Refused,
         BaseAuthAdmissionCoordinator::Denied, ActiveRecord::RecordNotFound,
         ::BaseFapiSilentAuthorization::Refused, OidcAuthorizationCodeIssuance::LifetimeExhausted
    refuse_pushed_authorization
  end

  def start_pushed_authorization_bootstrap(query, query_copies)
    issuance = BaseVisaCookieBootstrap.issue!(
      request_uri: query.fetch("request_uri"), client_id: query.fetch("client_id"), realm: authorization_surface,
      query_copies:,
    )
    session[BaseAdmissionBrowserBinding::BROWSER_NONCE_SESSION_KEY] = issuance.browser_nonce
    redirect_to(authorization_bootstrap_path(ticket: issuance.ticket), status: :see_other)
  end

  def pushed_auth_location(transaction, nonce, entry_intent)
    return issue_fapi_auth_handoff(transaction, nonce) unless entry_intent

    issue_fapi_auth_handoff(transaction, nonce, entry_intent:)
  end

  def par_navigation_query(required, optional: [])
    return unless document_navigation_request?
    return if speculative_navigation_request?

    pairs = URI.decode_www_form(request.query_string)
    query = pairs.to_h
    return unless pairs.size == query.size && (required - query.keys).empty? &&
      (query.keys - required - optional).empty? && query.values.none?(&:empty?)

    query
  rescue ArgumentError
    nil
  end

  def refuse_pushed_authorization
    render plain: "認証要求を確認できません。ログインを最初からやり直してください", status: :bad_request
  end
end
