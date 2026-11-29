# typed: false
# frozen_string_literal: true

class OidcRefreshTokenIssuer
  Resolved = Data.define(:usage, :verifier)

  Result =
    Data.define(
      :success, :token, :refresh_token, :reason, :token_response,
      :access_expires_at, :refresh_expires_at,
    ) do
      def success? = success

      def [](key)
        public_send(key)
      end

      def fetch(key)
        value = self[key]
        return value unless value.nil?

        raise KeyError, "key not found: #{key.inspect}"
      end
    end

  def self.call(refresh_token:, client_id: nil, resource_type: nil, dpop_jkt: nil, scope_resolver: nil,
                response_builder: nil, actor_guard: nil)
    new(
      refresh_token,
      client_id: client_id,
      resource_type: resource_type,
      dpop_jkt: dpop_jkt,
      scope_resolver: scope_resolver,
      response_builder: response_builder,
      actor_guard: actor_guard,
    ).call
  end

  def self.resolve(refresh_token:, resource_type: nil)
    new(refresh_token, resource_type: resource_type).resolve
  end

  public

  def initialize(refresh_token, client_id: nil, resource_type: nil, dpop_jkt: nil, scope_resolver: nil,
                 response_builder: nil, actor_guard: nil)
    @refresh_token = refresh_token
    @client_id = client_id
    @resource_type = resource_type.to_s
    @dpop_jkt = dpop_jkt
    @scope_resolver = scope_resolver
    # Build the response under the grant lock so a stop cannot race with issuance.
    @response_builder = response_builder
    # R5-WU06: optional caller-supplied block that locks the canonical actor (Zenith) and rechecks
    # its lifecycle/epoch before any OP row lock, held through the OP commit (one.md section 7.5).
    @actor_guard = actor_guard || ->(&block) { block.call }
  end

  def resolve
    parsed = parse_refresh_token
    return unless parsed

    public_id, verifier = parsed
    usage = find_usage(public_id)
    return unless usage

    Resolved.new(usage: usage, verifier: verifier)
  end

  def call
    resolved = resolve
    return failure(:invalid_format) unless resolved

    issue(resolved)
  end

  private

  attr_reader :client_id, :resource_type, :dpop_jkt, :scope_resolver, :response_builder, :actor_guard

  def issue(resolved)
    usage = resolved.usage
    verifier = resolved.verifier

    result = nil
    owner = connection_owner_for(usage.class)
    actor_guard.call do
      owner.connected_to(role: :writing) do
        usage.with_parent_and_self_lock do
          usage.class.uncached { usage.reload }
          return failure(:client_mismatch, token: usage) if client_id.present? && usage.oidc_client_id != client_id

          decision_time = usage.class.database_now
          return failure(:inactive_token, token: usage) unless usage.active?(decision_time)

          unless usage.refresh_token_digest_matches?(verifier)
            successor = step_up_successor(usage, verifier, decision_time)
            return failure(:invalid_digest, token: usage) unless successor
          end

          if response_builder && !scope_resolver
            raise ArgumentError, "refresh response requires a scope resolver"
          end

          effective_scope_tokens = scope_resolver&.call(usage)
          return failure(:invalid_scope, token: usage) if response_builder && !effective_scope_tokens.is_a?(Array)
          return failure(:invalid_scope, token: usage) if response_builder && effective_scope_tokens.empty?
          return failure(:invalid_dpop_proof, token: usage) if response_builder && dpop_jkt.blank?

          usage.activate_step_up_refresh_credential!(successor, now: decision_time) if successor
          result = issue_locked!(usage, decision_time, effective_scope_tokens)
        end
      end
    end
    result
  end

  def step_up_successor(usage, verifier, now)
    return unless response_builder && usage.is_a?(OpAppGrant)

    usage.pending_step_up_refresh_credential(verifier, now:)
  end

  def issue_locked!(usage, decision_time, effective_scope_tokens)
    touch_oidc_connection!(usage, now: decision_time)
    return success(token: usage, refresh_token: @refresh_token) unless response_builder

    # RFC 9449 section 5 lets a confidential client present a new DPoP key at refresh; the new access
    # token is bound to it, so the grant follows that key (adr/dpop-key-rotation-on-refresh.md).
    usage.update!(dpop_jkt:) unless usage.dpop_jkt == dpop_jkt

    token_response = response_builder.call(
      usage: usage, refresh_token: @refresh_token, now: decision_time, scope_tokens: effective_scope_tokens,
    )
    success(
      token: usage,
      refresh_token: @refresh_token,
      token_response: token_response,
      access_expires_at: decision_time + response_seconds(token_response, :expires_in).seconds,
      refresh_expires_at: usage.refresh_token_expires_at,
    )
  end

  def response_seconds(response, key)
    value = response[key] || response[key.to_s]
    seconds = value.is_a?(Integer) ? value : Integer(value.to_s, 10)
    raise ArgumentError, "RP token response #{key} is invalid" if seconds.negative?

    seconds
  rescue ArgumentError, TypeError
    raise ArgumentError, "RP token response #{key} is invalid"
  end

  def parse_refresh_token
    ClientToken.parse_refresh_token(@refresh_token)
  end

  # Each usage class lives on its own surface ticket database. The controller's
  # fixed endpoint realm must therefore select exactly one writing connection
  # and usage class before lookup; scanning all three surfaces would allow a
  # refresh request to cross the endpoint boundary before its realm check.
  def find_usage(public_id)
    context, usage_class = usage_context_and_class
    return unless context && usage_class

    context.connected_to(role: :writing) do
      usage_class.uncached do
        usage_class.includes(parent_device_session_association).find_by(public_id: public_id)
      end
    end
  end

  def parent_device_session_association
    case resource_type
    when "client" then :client_device_session
    when "operator" then :operator_device_session
    else raise ArgumentError, "unsupported OIDC refresh resource type"
    end
  end

  def usage_context_and_class
    case resource_type
    when "client" then [OpBaseAppRecord, OpAppGrant]
    when "operator" then [OpBaseOrgRecord, OpOrgGrant]
    end
  end

  def touch_oidc_connection!(usage, now: nil)
    connection = connection_for(usage)
    return unless connection

    connection.update!(last_used_at: now || usage.class.database_now)
  end

  def connection_for(usage)
    parent = usage.parent_token
    return nil unless parent

    parent.association(:oidc_connection).scope.find_by(client_id: usage.oidc_client_id)
  end

  def connection_owner_for(klass)
    owner = klass
    owner = owner.superclass until owner.connection_class? || owner == ApplicationRecord
    owner
  end

  def success(token:, refresh_token:, token_response: nil, access_expires_at: nil,
              refresh_expires_at: nil)
    Result.new(
      success: true,
      token: token,
      refresh_token: refresh_token,
      reason: nil,
      token_response: token_response,
      access_expires_at: access_expires_at,
      refresh_expires_at: refresh_expires_at,
    )
  end

  def failure(reason, token: nil)
    Result.new(
      success: false,
      token: token,
      refresh_token: nil,
      reason: reason,
      token_response: nil,
      access_expires_at: nil,
      refresh_expires_at: nil,
    )
  end
  public_class_method :call, :resolve
end
