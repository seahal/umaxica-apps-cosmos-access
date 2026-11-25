# typed: false
# frozen_string_literal: true

# Invoked inside the PAR consumer's writer transaction. The result and its same-browser
# retry receipt commit together; this path never rotates or creates Visa login authority.
class BaseFapiSilentAuthorization
  class Refused < StandardError; end

  Realm = Data.define(:resource_type, :root, :device, :code, :methods)
  private_constant :Realm

  REALMS = {
    "app" => Realm.new(
      "client", ClientToken, ClientDeviceSession, ClientOidcAuthorizationCode,
      BaseAppFapiAuthenticationProfile::OIDC_METHODS,
    ),
    "org" => Realm.new(
      "operator", OperatorToken, OperatorDeviceSession, OperatorOidcAuthorizationCode,
      { "passkey" => "webauthn" }.freeze,
    ),
  }.freeze
  private_constant :REALMS

  def self.call!(transaction:, current_root:)
    new(transaction:, current_root:).call!
  end
  public_class_method :call!

  def initialize(transaction:, current_root:)
    @transaction = transaction
    @current_root = current_root
    @realm = REALMS.fetch(transaction.surface)
  end

  public

  def call!
    unless transaction.oidc_prompt == "none" &&
        BaseAuthAdmissionCoordinator.base_fapi_authorization_parent?(transaction, surface: transaction.surface)
      raise Refused, "silent authorization parent is invalid"
    end

    code = issue_for_current_root
    return callback(error: "login_required") unless code

    callback(code:)
  end

  private

  attr_reader :transaction, :current_root, :realm

  def issue_for_current_root
    return unless current_root.is_a?(realm.root)

    transaction.with_lock do
      device = realm.device.lock.find_by(id: current_root.device_session_id)
      root = device && realm.root.lock.find_by(id: current_root.id, device_session_id: device.id)
      now = realm.root.database_now
      next unless usable_root?(root, device, now)

      finalize_reused_root!(root, now)
    end
  end

  def usable_root?(root, device, now)
    return false unless root && device.usable? && device.current_refresh_token_id == root.id &&
      root.active_status?(now) && root.absolute_session_expiry > now &&
      root.subject_public_id == device.subject_public_id && root.strict_authentication_context_value.normal?

    auth_time = root.authentication_event_at
    method = realm.methods[root.established_authentication_method]
    return false unless auth_time && auth_time <= now && method

    idle_deadline = now - SecurityTokenLifetimes.idle_ttl_for(realm.resource_type)
    return false if (root.last_used_at || root.created_at) < idle_deadline

    max_age = transaction.oidc_max_age
    max_age.nil? || (max_age.positive? && auth_time + max_age.seconds >= now)
  rescue AuthenticationContextValue::UnknownContextError
    false
  end

  def finalize_reused_root!(root, now)
    method = realm.methods.fetch(root.established_authentication_method)
    transaction.register_authentication!(
      actor_ref: root.subject_public_id, session_ref: root.public_id, auth_method: method,
      acr: BaseAppFapiAuthenticationProfile::ASSURANCE.fetch(method),
      authentication_event_at: root.authentication_event_at,
    )
    code = nil
    transaction.finalize_base! do |locked, _decision_time|
      code, = realm.code.issue!(transaction: locked, root:, now:)
      { status: :success, browser_session_ref: root.public_id }
    end
    code
  end

  def callback(code: nil, error: nil)
    OidcAuthorizeCoordinator.rp_redirect_url(
      redirect_uri: transaction.redirect_uri, resource_type: realm.resource_type,
      response_params: [[code ? "code" : "error", code || error], ["state", transaction.state]],
    )
  end
end
