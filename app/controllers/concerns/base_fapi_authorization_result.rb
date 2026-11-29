# typed: false
# frozen_string_literal: true

module BaseFapiAuthorizationResult
  extend ActiveSupport::Concern
  include ::BrowserNavigationRequest
  include ::BaseAdmissionBrowserBinding

  PROTOCOL_RESPONSE_KEYS = %w(code error error_description iss state).freeze
  MAX_QUERY_BYTES = 512
  PUBLIC_ID_PATTERN = /\A[A-Za-z0-9_-]{21}\z/

  public

  def show
    return render_invalid unless document_navigation_request?
    return render_invalid if speculative_navigation_request?

    parsed = parsed_result_query
    return render_invalid unless parsed

    transaction = OidcAuthorizationTransactionCoordinator.model_for(result_surface).includes(:par_context).find_by(
      transaction_id: parsed.fetch("transaction_ref"), surface: result_surface,
    )
    return render_invalid unless transaction && trusted_callback?(transaction)

    binding = validate_base_result_browser_binding!(transaction)
    payload = BaseAuthAdmissionCoordinator.consume_result_reference!(
      reference: parsed.fetch("result_ref"), surface: result_surface,
      transaction_ref: transaction.transaction_id, expected_intent: transaction.intent,
    )
    result_consumed = true
    finalized = VisaAppOidcAuthorizationResultFinalizer.call!(
      transaction:, binding:, result_payload: payload, current_root: current_session,
    )

    redirect_completed_base_authorization(transaction, finalized)
  rescue VisaAppOidcAuthorizationResultFinalizer::Refused
    return render_invalid unless result_consumed && transaction && trusted_callback?(transaction)

    redirect_to(
      authorization_callback_location(transaction, error: "access_denied"),
      status: :see_other,
      allow_other_host: true,
    )
  rescue BaseAuthAdmissionCoordinator::Denied => e
    if e.code == "return_binding_mismatch" && e.context["reason"] == "root_session_missing" &&
        request.headers["Sec-Fetch-Site"] == "cross-site" &&
        @op_browser_session_failure_reason == :missing_access_token
      return render(
        template: "visa/shared/continue_oidc_result", layout: false,
        locals: { continuation_path: url_for(action: :show, only_path: true, **parsed) },
      )
    end

    render_invalid
  rescue ActiveRecord::RecordNotFound, KeyError, ArgumentError
    render_invalid
  rescue Umaxica::Valkey::Unavailable, Umaxica::Valkey::OperationError
    render plain: "認証結果を確認できません。ログインを最初からやり直してください",
           status: :service_unavailable
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error(
      JitLogEvent.format("visa.oidc.result.unavailable", error_class: e.class.name),
    )
    render plain: "認証結果を確認できません。ログインを最初からやり直してください",
           status: :service_unavailable
  end

  private

  def redirect_completed_base_authorization(transaction, finalized)
    callback_location = authorization_callback_location(transaction, code: finalized.authorization_code)
    reset_session
    set_root_cookies!(finalized)
    redirect_to(
      callback_location,
      status: :see_other,
      allow_other_host: true,
    )
  end

  def apply_result_security_headers
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    policy = request.content_security_policy.clone
    policy.script_src(:none)
    policy.frame_ancestors(:none)
    policy.base_uri(:none)
    policy.form_action(:self)
    request.content_security_policy = policy
  end

  def parsed_result_query(reference_key: "result_ref")
    query = request.query_string.to_s
    return if query.bytesize > MAX_QUERY_BYTES

    pairs = URI.decode_www_form(query)
    return unless pairs.all? { |key, _value| [reference_key, "transaction_ref", "ri", "lx"].include?(key) }

    values = pairs.group_by(&:first).transform_values { |entries| entries.map(&:last) }
    return unless values.fetch(reference_key, []).one? && values.fetch("transaction_ref", []).one?
    return if values.any? { |_key, entries| entries.length != 1 }
    return if values.key?("ri") && RequestContextContract.allowed_regions.exclude?(values.fetch("ri").first)
    return if values.key?("lx") && %w(en ja).exclude?(values.fetch("lx").first)

    result_ref = values.fetch(reference_key).first
    transaction_ref = values.fetch("transaction_ref").first
    return unless result_ref.match?(AuthAdmissionBinding::REFERENCE_PATTERN) &&
      transaction_ref.match?(PUBLIC_ID_PATTERN)

    { reference_key => result_ref, "transaction_ref" => transaction_ref }
  rescue ArgumentError, EncodingError
    nil
  end

  def trusted_callback?(transaction)
    transaction.authenticated? && trusted_callback_destination?(transaction) &&
      !transaction.login_challenge_expired?(now: transaction.class.database_now)
  end

  def trusted_callback_destination?(transaction)
    client = OidcClientRegistry.find(transaction.client_id)
    OidcClientRegistry.par_client?(client, resource_type:) &&
      OidcClientRegistry.valid_redirect_uri?(
        client.client_id, transaction.redirect_uri, resource_type:,
      ) && transaction.response_type == "code" && transaction.scope.to_s.split.include?("openid") &&
      transaction.par_context&.issuer == OidcIssuer.for_resource_type(resource_type) &&
      transaction.par_context&.realm == result_surface &&
      !transaction.expired?(now: transaction.class.database_now)
  end

  def authorization_callback_location(transaction, code: nil, error: nil)
    uri = URI.parse(transaction.redirect_uri)
    raise ArgumentError, "registered callback must not contain a fragment" if uri.fragment.present?

    existing_pairs = URI.decode_www_form(uri.query.to_s)
    raise ArgumentError, "registered callback contains reserved response parameters" if
      existing_pairs.any? { |key, _value| PROTOCOL_RESPONSE_KEYS.include?(key) }

    response_pairs = [[code ? "code" : "error", code || error]]
    response_pairs << ["state", transaction.state] if transaction.state.present?
    response_pairs << ["iss", transaction.par_context.issuer]
    uri.query = URI.encode_www_form(existing_pairs + response_pairs)
    uri.to_s
  end

  def set_root_cookies!(finalized)
    root = finalized.root_token
    issue_dbsc_registration_header_for(root)
    service = AuthenticationCookieService.new(cookies, request)
    options = service.auth_cookie_options
    cookies[AuthenticationCookieName.access] = options.merge(
      value: finalized.access_token, expires: finalized.access_expires_at,
    )
    cookies[AuthenticationCookieName.refresh] = options.merge(
      value: finalized.refresh_token, expires: root.discard_at,
    )
    cookies.delete(AuthenticationCookieName.dbsc, service.auth_cookie_deletion_options) unless root.binding_method_dbsc?
  end

  def render_invalid
    render plain: "認証結果を確認できません。ログインを最初からやり直してください",
           status: :bad_request
  end
end
