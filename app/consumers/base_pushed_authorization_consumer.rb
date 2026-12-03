# typed: false
# frozen_string_literal: true

require "digest"

# The caller must establish an echoed Visa browser nonce before invoking consumption.
class BasePushedAuthorizationConsumer
  class Refused < StandardError
    # Set only when a browser query copy of a known PAR parameter disagrees with the pushed request.
    attr_reader :query_parameter

    def initialize(query_parameter: nil)
      @query_parameter = QUERY_COPY_PARAMETERS.include?(query_parameter) ? query_parameter : nil
      super()
    end
  end

  QUERY_COPY_PARAMETERS = %w(response_type redirect_uri scope state).freeze

  TOKEN = /\A[A-Za-z0-9_-]{43}\z/

  Realm = Data.define(:resource_type, :connection, :request, :receipt, :context, :bootstrap_ticket, :step_up_request)
  REALMS = {
    "app" => Realm.new(
      "client", OpBaseAppRecord, ClientOidcPushedRequest,
      ClientOidcParReceipt, ClientOidcParContext, ClientVisaBootstrapTicket, ClientOidcStepUpRequest,
    ),
    "org" => Realm.new(
      "operator", OpBaseOrgRecord, OperatorOidcPushedRequest,
      OperatorOidcParReceipt, OperatorOidcParContext, OperatorVisaBootstrapTicket, OperatorOidcStepUpRequest,
    ),
  }.freeze

  def self.reference_digest!(request_uri)
    prefix = OidcPushedAuthorizationRequestCoordinator::REQUEST_URI_PREFIX
    reference = request_uri.delete_prefix(prefix) if request_uri.is_a?(String) && request_uri.start_with?(prefix)
    raise Refused unless TOKEN.match?(reference)

    Digest::SHA256.digest(reference)
  end

  def self.validate_query_copies!(copies, request)
    copies.each do |name, value|
      matches =
        case name
        when "response_type" then value == "code" # PAR only persists code requests.
        when "redirect_uri" then value == request.redirect_uri
        when "scope"
          tokens = value.split(/ /, -1)
          tokens.none?(&:empty?) && tokens.size == tokens.uniq.size &&
          tokens.to_set == request.scope.split.to_set
        when "state"
          # An omitted pushed state is stored as "". The query value is not authorization input.
          request.state.is_a?(String) && (request.state.empty? || same_query_value?(value, request.state))
        else
          false
        end
      raise Refused.new(query_parameter: name) unless matches
    end
  end

  def self.same_query_value?(left, right)
    return false unless left.is_a?(String) && right.is_a?(String)

    ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.digest(left), Digest::SHA256.digest(right))
  end
  private_class_method :same_query_value?
  public_class_method :reference_digest!, :validate_query_copies!

  def initialize(client_id:, browser_nonce:, request_uri: nil, parent_digest: nil, realm:, step_up_session: nil,
                 query_copies: {})
    @step_up_session = step_up_session
    @query_copies = query_copies
    @realm = realm
    @models = REALMS.fetch(realm)
    @client_id = client_id
    raise Refused unless TOKEN.match?(browser_nonce) &&
      OidcClientRegistry.par_client?(OidcClientRegistry.find(client_id), resource_type: @models.resource_type)

    @digest = parent_digest || self.class.reference_digest!(request_uri)
    raise Refused unless @digest.bytesize == 32

    @browser_nonce = browser_nonce
    @browser_digest = Digest::SHA256.digest(Base64.urlsafe_decode64(browser_nonce))
    @issuer = OidcIssuer.for_resource_type(@models.resource_type)
  rescue ArgumentError, TypeError
    raise Refused
  end

  public

  def call(&)
    @models.connection.connected_to(role: :writing) do
      SignUpEmailPendingGuard.with_lock(
        namespace: "oidc:par:reference:#{@realm}", address_digest: @digest.unpack1("H*"),
        model_class: @models.request,
      ) do
        pending = @models.request.lock.find_by(reference_digest: @digest)
        now = @models.request.database_now
        pending ? consume!(pending, now, &) : retry_location!(now)
      end
    end
  end

  private

  def consume!(pending, now)
    raise Refused unless pending.expires_at > now && pending.client_id == @client_id &&
      pending.realm == @realm && pending.issuer == @issuer && registered?(pending.redirect_uri)

    self.class.validate_query_copies!(@query_copies, pending)

    step_up = @models.step_up_request.lock.find_by(reference_digest: @digest)
    step_up_callback = step_up_callback?(pending.redirect_uri)
    raise Refused unless step_up_callback == step_up.present?

    return consume_step_up!(pending, step_up, now) if step_up_callback

    transaction = OidcAuthorizationTransactionCoordinator.issue!(
      surface: @realm, intent: "authentication", params: authorization_parameters(pending), now:,
    ).transaction
    persist_context!(transaction, pending)
    entry_intent = pending.entry_intent if @realm == "app" && pending.entry_intent != "omitted"
    location = yield(transaction, @browser_nonce, entry_intent)
    finish_consumption!(transaction, pending, location)
  end

  def persist_context!(transaction, pending)
    @models.context.create!(
      transaction_id: transaction.id, issuer: @issuer, realm: @realm,
      dpop_jkt: pending.dpop_jkt, prompt: pending.prompt, max_age: pending.max_age, browser_digest: @browser_digest,
    )
  end

  def finish_consumption!(transaction, pending, location)
    @models.receipt.create!(
      reference_digest: @digest, transaction_id: transaction.id,
      original_location: receipt_location(transaction, location),
      expires_at: pending.expires_at,
    )
    pending.destroy!
    location
  end

  def consume_step_up!(pending, step_up, now)
    unless step_up.expires_at > now && step_up.acr == OidcAuthorizeRequestResolver::STEP_UP_ACR
      raise Refused
    end

    # Only Visa browser navigation can supply the current OP session.
    raise Refused unless @step_up_session

    binding = BaseStepUpSessionBinding.call(
      resource_type: @models.resource_type, client_id: @client_id, current_root: @step_up_session.call,
    )
    return refuse_step_up!(pending, "login_required") unless binding

    expectation = OidcClientAssertionStepUpExpectationValue.new(
      grant: binding.grant.public_id, subject: binding.root.subject_public_id,
    )
    expected_digest = OidcAuthorizeRequestResolver.step_up_claims_digest(expectation)
    unless ActiveSupport::SecurityUtils.secure_compare(step_up.claims_digest, expected_digest)
      return refuse_step_up!(pending, "login_required")
    end

    issuance = BaseStepUpAuthorization.call(
      surface: @realm, params: authorization_parameters(pending), binding:, browser_nonce: @browser_nonce, now:,
    )
    unless issuance
      BaseStepUpAudit.record_admission_refusal!(surface: @realm, pending:, grant: binding.grant)
      return refuse_step_up!(pending, "unmet_authentication_requirements")
    end

    transaction, handoff = issuance
    persist_context!(transaction, pending)
    auth_surface = ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(@realm.to_sym)
    location = URI.join(JumpRtSurface.issuer_origin(auth_surface), "/verification/handoff")
    location.query = URI.encode_www_form(entry_ref: handoff.reference)
    finish_consumption!(transaction, pending, location.to_s)
  end

  def refuse_step_up!(pending, error)
    location = OidcAuthorizeCoordinator.rp_redirect_url(
      redirect_uri: pending.redirect_uri, resource_type: @models.resource_type,
      response_params: [["error", error], ["state", pending.state]],
    )
    pending.destroy!
    location
  end

  def authorization_parameters(pending)
    {
      client_id: @client_id,
      redirect_uri: pending.redirect_uri,
      response_type: "code",
      scope: pending.scope,
      state: pending.state,
      nonce: pending.nonce,
      code_challenge: pending.code_challenge,
      code_challenge_method: pending.code_challenge_method,
      prompt: (pending.prompt == "omitted") ? nil : pending.prompt,
      max_age: (pending.max_age == -1) ? nil : pending.max_age,
    }
  end

  def retry_location!(now)
    receipt = @models.receipt.active_at(now).includes(par_context: :authorization_transaction)
      .find_by(reference_digest: @digest)
    context = receipt&.par_context
    transaction = context&.authorization_transaction
    raise Refused unless context && transaction&.client_id == @client_id && context.issuer == @issuer &&
      context.realm == @realm && registered?(transaction.redirect_uri) &&
      ActiveSupport::SecurityUtils.secure_compare(context.browser_digest, @browser_digest)

    self.class.validate_query_copies!(@query_copies, transaction)
    receipt_location(transaction, receipt.original_location)
  end

  def receipt_location(transaction, location)
    return location unless transaction.oidc_prompt == "none"

    query = URI.parse(location).query
    return location unless query && URI.decode_www_form(query).any? { |key, _| key == "code" }

    OidcAuthorizeCoordinator.error_redirect_url(
      redirect_uri: transaction.redirect_uri, resource_type: @models.resource_type,
      error: "invalid_request_uri", state: transaction.state,
    )
  end

  def step_up_callback?(uri)
    path = AuthBoundaryAuthorityMap::BASE_STEP_UP_CALLBACK_PATHS[@client_id]
    path.present? && URI.parse(uri).path == path
  end

  def registered?(uri)
    OidcClientRegistry.valid_redirect_uri?(@client_id, uri, resource_type: @models.resource_type)
  end
end
