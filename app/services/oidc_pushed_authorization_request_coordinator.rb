# typed: false
# frozen_string_literal: true

require "base64"
require "digest"

class OidcPushedAuthorizationRequestCoordinator < ApplicationService
  Result =
    Data.define(:request_uri, :expires_in, :error, :status) do
      def success? = error.nil?
    end

  SurfaceModels = Data.define(:pushed_request, :par_receipt, :authorization_transaction, :step_up_request)
  SURFACE_MODELS = {
    "app" => SurfaceModels.new(
      pushed_request: ClientOidcPushedRequest,
      step_up_request: ClientOidcStepUpRequest,
      par_receipt: ClientOidcParReceipt,
      authorization_transaction: ClientOidcAuthorizationTransaction,
    ),
    "org" => SurfaceModels.new(
      pushed_request: OperatorOidcPushedRequest,
      step_up_request: OperatorOidcStepUpRequest,
      par_receipt: OperatorOidcParReceipt,
      authorization_transaction: OperatorOidcAuthorizationTransaction,
    ),
  }.freeze
  RESOURCE_TYPES = { "app" => "client", "org" => "operator" }.freeze
  ALLOWED_PARAMETERS = %w(
    client_id client_assertion_type client_assertion response_type redirect_uri scope state nonce
    code_challenge code_challenge_method dpop_jkt prompt max_age response_mode claims acr_values
  ).freeze
  REQUIRED_PARAMETERS = %w(
    client_id client_assertion_type client_assertion response_type redirect_uri scope
    code_challenge code_challenge_method
  ).freeze
  CLIENT_ASSERTION_MAX_BYTES = 8 * 1024
  MAX_NONCE_BYTES = 512
  REQUEST_URI_BYTES = 32
  REQUEST_URI_PREFIX = "urn:ietf:params:oauth:request_uri:"
  REQUEST_TTL_SECONDS = 60
  PER_CLIENT_PENDING_LIMIT = 1_000
  MAX_REFERENCE_COLLISION_RETRIES = 5
  DPOP_JKT_PATTERN = /\A[A-Za-z0-9_-]{43}\z/

  class << self
    public

    def call(surface:, fields:, dpop_proof: nil)
      models = models_for(surface)
      input = validate_fields!(fields)
      resource_type = RESOURCE_TYPES.fetch(surface.to_s)
      client = registered_client!(input.fetch("client_id"), resource_type:)
      assertion = authenticate_client!(client:, input:, resource_type:)
      return failure("invalid_client", :unauthorized, surface:, reason: "client_unauthenticated") unless
        assertion.authenticated?
      if assertion.step_up_claims_state == :invalid
        return failure("invalid_client", :unauthorized, surface:, reason: "step_up_claims_invalid")
      end

      dpop_jkt = verify_optional_dpop!(dpop_proof:, input:, resource_type:)
      return failure("invalid_dpop_proof", :bad_request, surface:, reason: "dpop_proof_rejected") if dpop_jkt == false

      dpop_jkt ||= input.fetch("dpop_jkt", "")

      validated = validate_authorization_request!(input:, resource_type:)
      validate_step_up_request!(input:, validated:, expectation: assertion.step_up_expectation)
      reference, expires_at = store_request!(
        models:, input:, validated:, resource_type:, surface:,
        expectation: assertion.step_up_expectation, dpop_jkt:,
      )
      expires_in = remaining_lifetime!(models.pushed_request, Digest::SHA256.digest(reference), expires_at)
      Result.new(
        request_uri: "#{REQUEST_URI_PREFIX}#{reference}", expires_in:, error: nil, status: :created,
      )
    rescue InvalidInput, OidcAuthorizeRequestResolver::UnmetAuthenticationRequirements,
           OidcAuthorizeRequestResolver::UnsupportedPrompt, OidcClientRegistry::InvalidRedirectUri => e
      failure("invalid_request", :bad_request, surface:, exception: e)
    rescue TooManyRequests => e
      failure("rate_limited", :too_many_requests, surface:, exception: e)
    rescue OidcClientRegistry::ClientNotFound => e
      failure("invalid_client", :unauthorized, surface:, exception: e)
    rescue OidcClientRegistry::ClientAuthenticationConfigurationError => e
      failure("temporarily_unavailable", :service_unavailable, surface:, exception: e)
    rescue OidcAuthorizeRequestResolver::InvalidScope => e
      failure("invalid_scope", :bad_request, surface:, exception: e)
    rescue OidcAuthorizeRequestResolver::RequestError => e
      failure(e.error, :bad_request, surface:, exception: e)
    end

    private

    # Diagnostic only: the response body carries just the OAuth error code, so the log names the
    # rejecting check. It records the exception class and raising method, never request values.
    def failure(error, status, surface:, reason: nil, exception: nil)
      Rails.logger.warn(
        JitLogEvent.format(
          "oidc.par.rejected",
          surface: surface.to_s, error:, status: status.to_s,
          reason: reason || exception.class.name, raised_in: raising_method(exception),
        ),
      )
      Result.new(request_uri: nil, expires_in: nil, error:, status:)
    end

    def raising_method(exception)
      return nil unless exception

      location = exception.backtrace_locations&.find { |loc| loc.path.include?("/app/") }
      location && "#{File.basename(location.path)}:#{location.lineno}:#{location.base_label}"
    end

    def models_for(surface)
      SURFACE_MODELS.fetch(surface.to_s) do
        raise ArgumentError, "unsupported OIDC PAR surface: #{surface.inspect}"
      end
    end

    def validate_fields!(fields)
      raise InvalidInput unless fields.is_a?(Hash)
      raise InvalidInput unless (fields.keys - ALLOWED_PARAMETERS).empty?

      missing_required_field =
        REQUIRED_PARAMETERS.any? do |key|
          !fields[key].is_a?(String) || fields[key].blank?
        end
      raise InvalidInput if missing_required_field

      validate_optional_fields!(fields)
      raise InvalidInput unless fields.fetch("client_assertion_type") == OidcClientAssertionJwt::ASSERTION_TYPE
      raise InvalidInput unless fields.fetch("client_assertion").bytesize <= CLIENT_ASSERTION_MAX_BYTES
      raise InvalidInput if %w(prompt max_age).any? { |key| fields.key?(key) && fields.fetch(key).empty? }
      raise InvalidInput if fields.key?("response_mode") && fields.fetch("response_mode") != "query"

      fields
    end

    def validate_optional_fields!(fields)
      raise InvalidInput if %w(state nonce).any? do |key|
        fields.key?(key) && (!fields[key].is_a?(String) || fields[key].blank?)
      end
      raise InvalidInput if fields.key?("dpop_jkt") && !fields["dpop_jkt"].is_a?(String)
      raise InvalidInput if fields.key?("nonce") && fields.fetch("nonce").bytesize > MAX_NONCE_BYTES
      raise InvalidInput if fields.key?("dpop_jkt") && !canonical_dpop_jkt?(fields.fetch("dpop_jkt"))
    end

    def canonical_dpop_jkt?(value)
      return false unless value.is_a?(String) && value.match?(DPOP_JKT_PATTERN)

      decoded = Base64.urlsafe_decode64("#{value}=")
      decoded.bytesize == 32 && Base64.urlsafe_encode64(decoded, padding: false) == value
    rescue ArgumentError
      false
    end

    def registered_client!(client_id, resource_type:)
      client = OidcClientRegistry.find!(client_id)
      raise InvalidInput unless OidcClientRegistry.par_client?(client, resource_type:)

      client
    end

    def authenticate_client!(client:, input:, resource_type:)
      endpoint = OidcIssuer.pushed_authorization_request_endpoint(resource_type)
      OidcClientRegistry.verify_client_assertion(
        client.client_id, input.fetch("client_assertion"), token_url: endpoint,
      )
    end

    def verify_optional_dpop!(dpop_proof:, input:, resource_type:)
      return nil if dpop_proof.blank?
      return false unless dpop_proof.is_a?(String) && dpop_proof.bytesize <= CLIENT_ASSERTION_MAX_BYTES

      proof = DpopProofVerifier.new(
        proof_jwt: dpop_proof,
        request_method: "POST",
        request_uri: OidcIssuer.pushed_authorization_request_endpoint(resource_type),
        resource_type: resource_type,
      ).call
      return false unless proof.valid?

      return false if input.key?("dpop_jkt") &&
        !ActiveSupport::SecurityUtils.secure_compare(proof.jkt, input.fetch("dpop_jkt"))

      proof.jkt
    end

    def validate_authorization_request!(input:, resource_type:)
      params = input.slice(*OidcAuthorizeRequestResolver::PARAMETER_NAMES).symbolize_keys
      OidcAuthorizeRequestResolver.call(params:, resource: nil, resource_type:)
    end

    def validate_step_up_request!(input:, validated:, expectation:)
      callback = AuthBoundaryAuthorityMap::BASE_STEP_UP_CALLBACK_PATHS[validated.client.client_id]
      step_up_callback = callback.present? && URI.parse(input.fetch("redirect_uri")).path == callback
      raise InvalidInput unless validated.step_up_requested == step_up_callback
      raise InvalidInput unless expectation.present? == step_up_callback
      return unless step_up_callback

      raise InvalidInput unless validated.prompt == "login" &&
        [expectation.grant, expectation.subject].all? { |value| value.match?(/\A[A-Za-z0-9_-]{1,128}\z/) }
    end

    def store_request!(models:, input:, validated:, resource_type:, surface:, expectation:, dpop_jkt:)
      client_id = validated.client.client_id
      reference = nil
      expires_at = nil
      retries = 0

      begin
        SignUpEmailPendingGuard.with_lock(
          address_digest: client_id,
          namespace: "oidc:par:quota:#{surface}",
          model_class: models.pushed_request,
        ) do
          active_count = models.pushed_request.where(client_id:).where("expires_at > clock_timestamp()").count
          raise TooManyRequests if active_count >= PER_CLIENT_PENDING_LIMIT

          reference = SecureRandom.urlsafe_base64(REQUEST_URI_BYTES, false)
          reference_digest = Digest::SHA256.digest(reference)
          SignUpEmailPendingGuard.with_lock(
            address_digest: reference_digest.unpack1("H*"),
            namespace: "oidc:par:reference:#{surface}",
            model_class: models.pushed_request,
          ) do
            collision = models.pushed_request.exists?(reference_digest:) ||
              models.par_receipt.exists?(reference_digest:)
            raise ReferenceCollision if collision

            now = models.pushed_request.database_now
            expires_at = now + REQUEST_TTL_SECONDS.seconds
            persist_pending_request!(
              models:, reference_digest:, input:, validated:, resource_type:, surface:, client_id:,
              now:, expires_at:, expectation:, dpop_jkt:,
            )
          end
        end
      rescue ReferenceCollision
        retries += 1
        retry if retries < MAX_REFERENCE_COLLISION_RETRIES
        raise ActiveRecord::RecordNotUnique, "could not allocate a unique PAR reference"
      end

      [reference, expires_at]
    end

    def persist_pending_request!(models:, reference_digest:, input:, validated:, resource_type:, surface:, client_id:,
                                 now:, expires_at:, expectation:, dpop_jkt:)
      models.pushed_request.create!(
        reference_digest:,
        issuer: OidcIssuer.for_resource_type(resource_type),
        realm: surface,
        client_id:,
        redirect_uri: input.fetch("redirect_uri"),
        scope: validated.scope,
        state: input.fetch("state", ""),
        nonce: input.fetch("nonce", ""),
        dpop_jkt:,
        code_challenge: input.fetch("code_challenge"),
        code_challenge_method: "S256",
        prompt: validated.prompt || "omitted",
        max_age: validated.max_age.nil? ? -1 : validated.max_age,
        created_at: now,
        expires_at:,
      )
      return unless validated.step_up_requested

      models.step_up_request.create!(
        reference_digest:,
        claims_digest: OidcAuthorizeRequestResolver.step_up_claims_digest(expectation),
        acr: OidcAuthorizeRequestResolver::STEP_UP_ACR,
        created_at: now,
        expires_at:,
      )
    end

    def remaining_lifetime!(model, reference_digest, expires_at)
      remaining = model.where(reference_digest:).pick(
        Arel.sql("FLOOR(EXTRACT(EPOCH FROM (expires_at - clock_timestamp())))::integer"),
      )
      raise ActiveRecord::RecordNotFound if remaining.nil? || remaining <= 0 || expires_at <= model.database_now

      [remaining, REQUEST_TTL_SECONDS].min
    end
  end

  class InvalidInput < StandardError; end

  class TooManyRequests < StandardError; end

  class ReferenceCollision < StandardError; end
  private_constant :InvalidInput, :TooManyRequests, :ReferenceCollision
  public_class_method :call
end
