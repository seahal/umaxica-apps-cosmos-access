# typed: false
# frozen_string_literal: true

module BasePushedAuthorizationNavigation
  extend ActiveSupport::Concern

  include BrowserNavigationRequest
  include BaseAdmissionBrowserBinding

  private

  PAR_NAVIGATION_REQUIRED = %w(client_id request_uri).freeze
  PAR_NAVIGATION_OPTIONAL = %w(response_type scope redirect_uri state).freeze
  REPORTABLE_PARAMETER_NAME = /\A[a-z_]{1,32}\z/

  def start_pushed_authorization
    query = par_navigation_query(PAR_NAVIGATION_REQUIRED, optional: PAR_NAVIGATION_OPTIONAL)
    return refuse_pushed_authorization(unexpected_parameters: unexpected_par_query_parameters) unless query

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
  # An unknown, expired, consumed or foreign request_uri surfaces as a refusal or a missing pushed
  # request on this path. A query copy that disagrees with the pushed request names that parameter.
  rescue BasePushedAuthorizationConsumer::Refused => e
    refuse_query_copy_or_request_uri(e)
  rescue BaseVisaCookieBootstrap::Refused, ActiveRecord::RecordNotFound
    refuse_pushed_authorization(request_uri_invalid: true)
  rescue BaseAuthAdmissionCoordinator::Denied, ::BaseFapiSilentAuthorization::Refused,
         OidcAuthorizationCodeIssuance::LifetimeExhausted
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

  # Parameters a PAR navigation must not carry (for example nonce outside the pushed request).
  # `state` is checked against the pushed request: a stored state must match, and a state that
  # exists only on the query is ignored. Only names that look like OAuth parameter names are
  # reported back.
  def unexpected_par_query_parameters
    names = URI.decode_www_form(request.query_string).map(&:first)
    names.uniq!
    names -= PAR_NAVIGATION_REQUIRED + PAR_NAVIGATION_OPTIONAL
    names.grep(REPORTABLE_PARAMETER_NAME).sort
  rescue ArgumentError
    []
  end

  # The page names the reason so an RP developer (and conformance review) can tell why the request
  # was refused; it reveals nothing beyond what the request itself carried.
  def refuse_query_copy_or_request_uri(error)
    if error.query_parameter
      refuse_pushed_authorization(unexpected_parameters: [error.query_parameter])
    else
      refuse_pushed_authorization(request_uri_invalid: true)
    end
  end

  def refuse_pushed_authorization(unexpected_parameters: [], request_uri_invalid: false)
    message =
      if unexpected_parameters.any?
        t("visa.authorization_request.unexpected_parameters", names: unexpected_parameters.join(", "))
      elsif request_uri_invalid
        t("visa.authorization_request.request_uri_invalid")
      else
        t("visa.authorization_request.invalid")
      end
    render plain: message, status: :bad_request
  end
end
