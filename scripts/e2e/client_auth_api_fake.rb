# frozen_string_literal: true

require "base64"
require "json"
require "openssl"
require "fileutils"

# E2E-only response boundary for Auth's fixed Base App API and JWKS requests. Auth still signs its
# production request JWTs, verifies response JWTs, and performs all WebAuthn and credential-record
# verification before a result reaches this adapter.
module RailsE2eClientAuthApiFake
  module_function

  API_URL = "https://www.umaxica.app/api/v0/client-authentication-proof"
  JWKS_URL = "https://www.umaxica.app/.well-known/jwks.json"
  RESPONSE_ISSUER = "BASE_APP"
  SUBJECTS = { app: "passkey-e2e-user-0001", org: "01ARZ3NDEKTSV4RR" }.freeze
  IDENTIFIERS = { "passkey-e2e@example.test" => :app, "+819012345678" => :app }.freeze
  SEED_REALMS = { "appSignIn" => :app, "orgSignIn" => :org, "appStepUp" => :app, "orgStepUp" => :org }.freeze
  RESPONSE_ATTRIBUTES = {
    "passkey_identity_lookup" => { "resolved" => %w(sub), "not_active" => [] },
    "credential_lookup" => { "credential" => %w(credential_record sign_count sub), "not_active" => [] },
    "credential_commit" => { "verified" => %w(authentication_epoch sub), "not_active" => [], "replay" => [] },
    "step_up_account_status" => {
      "verified" => %w(authentication_epoch available_methods security_mode_id sub), "not_active" => [],
    },
    "settings_passkey_admission" => { "admitted" => %w(deadline excluded_credentials sub user_handle) },
    "settings_passkey_candidate" => { "candidate_received" => %w(result_ref) },
    "registration_start" => {
      "started" => %w(deadline registration_id sub user_handle), "unavailable" => [], "ineligible" => [],
    },
    "registration_credential" => {
      "completed" => %w(registration_id sub), "credential_rejected" => [], "conflict" => [],
    },
  }.freeze
  OPERATION_HANDLERS = {
    "passkey_identity_lookup" => :passkey_identity_lookup,
    "credential_lookup" => :credential_lookup,
    "credential_commit" => :credential_commit,
    "step_up_account_status" => :step_up_account_status,
    "settings_passkey_admission" => :settings_passkey_admission,
    "settings_passkey_candidate" => :settings_passkey_candidate,
    "registration_start" => :registration_start,
    "registration_credential" => :registration_credential,
  }.freeze
  BASE_CLAIMS = %w(aud exp iat iss jti operation request_id result).freeze
  UUID_V4 = /\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i

  class State
    attr_reader :mutex, :credentials, :registrations, :seed_path, :seed_documents

    def initialize
      run_id = ENV.fetch("VALKEY_NAMESPACE_RUN_ID")
      unless run_id.match?(/\Arails-e2e-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i)
        raise ArgumentError, "Rails browser E2E run id is invalid"
      end

      @mutex = Mutex.new
      @credentials = { app: {}, org: {} }
      @registrations = {}
      @seed_path = Rails.root.join("tmp/e2e-rails", run_id, "webauthn-seeds.json")
      @seed_documents =
        SEED_REALMS.to_h do |seed_name, realm|
          key = OpenSSL::PKey::EC.generate("prime256v1")
          user_handle = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
          credential_id = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
          [seed_name, {
            "rpId" => ENV.fetch("WEBAUTHN_#{realm.to_s.upcase}_RP_ID"),
            "credentialId" => credential_id,
            "userHandle" => user_handle,
            "privateKey" => Base64.strict_encode64(key.private_to_der),
          },]
        end
    end
  end

  STATE = State.new

  class Adapter < Faraday::Adapter
    def call(env)
      super
      body, status = RailsE2eClientAuthApiFake.response_for(env)
      save_response(env, status, body, { "Content-Type" => "application/json" })
      @app.call(env)
    end
  end

  module ConnectionBuilder
    def build(url:, open_timeout:, read_timeout:, require_https:, write_timeout: nil, require_public_address: false)
      return super unless RailsE2eClientAuthApiFake.fixed_base_target?(url)

      RailsE2eClientAuthApiFake.build_fake_connection(
        url:, open_timeout:, read_timeout:, require_https:, write_timeout:, require_public_address:,
      )
    end
  end

  class Connection < Faraday::Connection; end

  def install!
    FileUtils.mkdir_p(STATE.seed_path.dirname, mode: 0o700)
    seed_credentials!
    File.write(STATE.seed_path, JSON.generate(STATE.seed_documents), mode: "w", perm: 0o600)
    OutboundHttp::Connection.singleton_class.prepend(ConnectionBuilder)
  end

  def fixed_base_target?(url)
    uri = URI.parse(url.to_s)
    uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil? &&
      [["www.umaxica.app", "/api/v0/client-authentication-proof"], ["www.umaxica.app", "/.well-known/jwks.json"]]
        .include?([uri.host, uri.path])
  rescue URI::InvalidURIError
    false
  end

  def allowed_request?(method, url)
    uri = URI.parse(url.to_s)
    fixed_base_target?(uri) && uri.is_a?(URI::HTTPS) &&
      ((method.to_s.casecmp("post").zero? && uri.path == "/api/v0/client-authentication-proof") ||
        (method.to_s.casecmp("get").zero? && uri.path == "/.well-known/jwks.json"))
  rescue URI::InvalidURIError
    false
  end

  def build_fake_connection(url:, open_timeout:, read_timeout:, require_https:, write_timeout:, require_public_address:)
    uri = url.is_a?(URI::Generic) ? url.dup : URI.parse(url.to_s)
    unless require_https && uri.is_a?(URI::HTTPS) && !require_public_address && fixed_base_target?(uri)
      raise OutboundHttp::Connection::InsecureEndpointError, "E2E Base API target failed outbound policy"
    end

    Connection.new(url: uri) do |builder|
      builder.request(:url_encoded)
      builder.adapter(Adapter)
      builder.options.open_timeout = open_timeout
      builder.options.timeout = read_timeout
      builder.options.write_timeout = write_timeout if write_timeout
    end
  end

  def cleanup!
    FileUtils.rm_f(STATE.seed_path)
    Dir.rmdir(STATE.seed_path.dirname) if STATE.seed_path.dirname.directory? && Dir.empty?(STATE.seed_path.dirname)
  rescue Errno::ENOTEMPTY
    nil
  end

  def seed_path = STATE.seed_path

  def response_for(env)
    case [env.method, env.url.to_s]
    when [:get, JWKS_URL]
      [JSON.generate(JitSecurityJwtRegistry.jwks_for(JitSecurityJwtRegistry.oidc_client(RESPONSE_ISSUER).id)), 200]
    when [:post, API_URL]
      [JSON.generate("response_jwt" => response_jwt_for(env.body.to_s)), 200]
    else
      raise RailsE2eHttpDenyTransport::ExternalCommunicationError,
            "Rails browser E2E refused outbound request to #{env.url.host}"
    end
  end

  def response_jwt_for(body)
    payload = JSON.parse(body)
    raise ArgumentError,
          "E2E API request shape is invalid" unless payload.is_a?(Hash) && payload.keys == ["request_jwt"]

    request = verified_request(payload.fetch("request_jwt"))
    operation = request.fetch("operation")
    attributes = request.except(*%w(aud exp iat iss jti operation request_id))
    result, claims = operation_result(operation, attributes, realm_for(request))
    now = Time.current.to_i
    response_claims = {
      "iss" => JumpRtSurface.return_origin(RESPONSE_ISSUER),
      "aud" => JumpRtSurface.issuer_origin(ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(realm_for(request))),
      "iat" => now,
      "exp" => now + ClientAuthApiRequestJwt::TTL_SECONDS,
      "jti" => SecureRandom.uuid,
      "request_id" => request.fetch("request_id"),
      "operation" => operation,
      "result" => result,
    }.merge(claims)
    JitSecurityJwtKeyring.encode(
      response_claims, typ: ClientAuthApiResponseVerifier::TOKEN_TYPE,
                       issuer_id: JitSecurityJwtRegistry.oidc_client(RESPONSE_ISSUER).id,
    )
  rescue JSON::ParserError, KeyError, ArgumentError, TypeError, JWT::DecodeError, OpenSSL::PKey::PKeyError
    raise RailsE2eHttpDenyTransport::ExternalCommunicationError,
          "Rails browser E2E rejected an invalid Base API request"
  end

  def verified_request(token)
    claims, header = JWT.decode(token, nil, false)
    raise ArgumentError, "E2E request JOSE header is invalid" unless
      header.is_a?(Hash) && header["alg"] == JitSecurityJwtJwk::ALGORITHM &&
        header["typ"] == ClientAuthApiRequestJwt::TOKEN_TYPE &&
        (header.keys & ClientAuthApiResponseVerifier::FORBIDDEN_HEADERS).empty?

    realm = realm_for(claims)
    issuer = JumpRtSurface.issuer_origin(ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(realm))
    audience = JumpRtSurface.return_origin(RESPONSE_ISSUER)
    key = JitSecurityJwtRegistry.surface(ClientAuthApiRequestJwt::AUTH_SURFACES.fetch(realm))
      .public_key_for(header.fetch("kid"))
    claims, = JWT.decode(
      token, key, true,
      algorithms: [JitSecurityJwtJwk::ALGORITHM],
      required_claims: %w(aud exp iat iss jti operation request_id),
      verify_expiration: true,
      verify_not_before: false,
      verify_iat: false,
      leeway: 0,
      verify_iss: true,
      iss: issuer,
      verify_aud: true,
      aud: audience,
    )
    operation = claims.fetch("operation")
    RESPONSE_ATTRIBUTES.fetch(operation) { raise ArgumentError, "unsupported E2E API operation" }
    raise ArgumentError, "E2E Org API operation is unsupported" if realm == :org &&
      ClientAuthApiRequestJwt::ORG_OPERATIONS.exclude?(operation)

    required_attributes = ClientAuthApiRequestJwt::OPERATION_ATTRIBUTES.fetch(operation)
    raise ArgumentError, "E2E request claims do not match operation" unless
      claims.keys.sort == (%w(aud exp iat iss jti operation request_id) + required_attributes).sort
    raise ArgumentError, "E2E request identifiers are invalid" unless
      UUID_V4.match?(claims.fetch("jti")) && UUID_V4.match?(claims.fetch("request_id"))

    claims
  end

  def realm_for(claims)
    ClientAuthApiRequestJwt::AUTH_SURFACES.find do |_realm, namespace|
      claims["iss"] == JumpRtSurface.issuer_origin(namespace)
    end&.first || raise(ArgumentError, "E2E API request issuer is unsupported")
  end

  def operation_result(operation, attributes, realm)
    STATE.mutex.synchronize { public_send(OPERATION_HANDLERS.fetch(operation), attributes, realm) }
  end

  def passkey_identity_lookup(attributes, _realm)
    subject = IDENTIFIERS.key?(attributes.fetch("identifier")) ? SUBJECTS.fetch(:app) : nil
    subject ? ["resolved", { "sub" => subject }] : ["not_active", {}]
  end

  def credential_lookup(attributes, realm)
    credential = STATE.credentials.fetch(realm).fetch(attributes.fetch("credential_id"), nil)
    return ["not_active", {}] unless credential

    ["credential", credential.slice("credential_record", "sign_count", "sub")]
  end

  def credential_commit(attributes, realm)
    credential = STATE.credentials.fetch(realm).fetch(attributes.fetch("credential_id"), nil)
    valid = credential && credential.fetch("sub") == attributes.fetch("sub") &&
      attributes.fetch("user_verified") == true && attributes.fetch("user_present") == true &&
      attributes.fetch("sign_count") > credential.fetch("sign_count")
    return ["not_active", {}] unless valid

    credential["sign_count"] = attributes.fetch("sign_count")
    ["verified", { "authentication_epoch" => 1, "sub" => attributes.fetch("sub") }]
  end

  def step_up_account_status(attributes, realm)
    subject = SUBJECTS.fetch(realm)
    return ["not_active", {}] unless attributes.fetch("sub") == subject

    ["verified", step_up_claims(realm, subject)]
  end

  def settings_passkey_admission(_attributes, _realm)
    user_handle = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    ["admitted", {
      "sub" => SUBJECTS.fetch(:app),
      "user_handle" => user_handle,
      "excluded_credentials" => STATE.credentials.fetch(:app).keys,
      "deadline" => Time.current.to_i + 300,
    },]
  end

  def settings_passkey_candidate(attributes, _realm)
    credential = request_credential(attributes, realm: :app)
    store_credential(credential, realm: :app)
    ["candidate_received", { "result_ref" => SecureRandom.hex(32) }]
  end

  def registration_start(attributes, _realm)
    registration_id = PublicId.generate
    user_handle = Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false)
    STATE.registrations[registration_id] = attributes.slice("mth", "cer", "browser_digest")
    ["started", {
      "sub" => registration_id,
      "registration_id" => registration_id,
      "user_handle" => user_handle,
      "deadline" => Time.current.to_i + 300,
    },]
  end

  def registration_credential(attributes, _realm)
    registration = STATE.registrations.fetch(attributes.fetch("reg"))
    unless registration == attributes.slice("mth", "cer", "browser_digest") &&
        attributes.fetch("sub") == attributes.fetch("reg")
      raise ArgumentError, "telephone registration binding changed"
    end

    credential = request_credential(attributes, realm: :app)
    store_credential(credential, realm: :app)
    ["completed", { "sub" => attributes.fetch("reg"), "registration_id" => attributes.fetch("reg") }]
  end

  def step_up_claims(realm, subject)
    claims = { "sub" => subject, "security_mode_id" => ((realm == :org) ? SecurityModeConfigurable::ADVANCED : SecurityModeConfigurable::NORMAL) }
    if realm == :app
      claims["authentication_epoch"] = 1
      claims["available_methods"] = %w(passkey)
    end
    claims
  end

  def request_credential(attributes, realm:)
    record = ClientAuthCredentialRecordVerifier.new(token: attributes.fetch("crd"), realm:).call
    raise ArgumentError, "E2E credential record is invalid" unless record.verified? &&
      record.claims.fetch("sub") == attributes.fetch("sub") &&
      record.claims.fetch("credential_id") == attributes.fetch("cid") &&
      Base64.urlsafe_encode64(record.claims.fetch("public_key").b, padding: false) == attributes.fetch("cpk") &&
      record.claims.fetch("user_handle") == attributes.fetch("uh") &&
      record.claims.fetch("sign_count") == attributes.fetch("cnt") &&
      record.claims.fetch("backup_eligible") == attributes.fetch("be")

    {
      "sub" => record.claims.fetch("sub"),
      "credential_id" => record.claims.fetch("credential_id"),
      "credential_record" => attributes.fetch("crd"),
      "sign_count" => attributes.fetch("cnt"),
    }
  end

  def store_credential(credential, realm:)
    STATE.credentials.fetch(realm)[credential.fetch("credential_id")] = credential
  end

  def seed_credentials!
    STATE.seed_documents.each do |seed_name, document|
      realm = SEED_REALMS.fetch(seed_name)
      key = OpenSSL::PKey.read(Base64.strict_decode64(document.fetch("privateKey")))
      cose_key = COSE::Key::EC2.from_pkey(key.public_key)
      cose_key.alg = COSE::Algorithm.by_name("ES256").id
      credential_id = document.fetch("credentialId")
      public_key = cose_key.serialize
      public_key = Base64.urlsafe_encode64(public_key, padding: false) if realm == :app
      record = ClientAuthCredentialRecordJwt.issue(
        sub: SUBJECTS.fetch(realm), credential_id:, public_key:,
        user_handle: document.fetch("userHandle"), backup_eligible: false, sign_count: 0, realm:,
      )
      STATE.credentials.fetch(realm)[credential_id] = {
        "sub" => SUBJECTS.fetch(realm),
        "credential_id" => credential_id,
        "credential_record" => record,
        "sign_count" => 0,
      }
      document["credentialRecord"] = record
    end
  end
end
