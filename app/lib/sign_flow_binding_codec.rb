# typed: false
# frozen_string_literal: true

# Signed page context. The admission and browser locator must be verified independently.
class SignFlowBindingCodec
  PURPOSE = "auth_app_sign_flow_phase"
  MAX_LENGTH = 768
  KINDS = %w(sign_in sign_up).freeze
  Binding = Data.define(:kind, :surface, :flow_public_id, :phase, :generation, :expires_at)

  class << self
    public

    def encode(flow)
      kind, generation = flow_context(flow)
      binding = Binding.new(kind, "app", flow.public_id, flow.step, generation, flow.expires_at.to_i)
      raise ArgumentError, "invalid persisted sign flow context" unless valid?(binding)

      payload = binding.to_h.stringify_keys.transform_keys { |key| KEYS.fetch(key) }
      return SignInFlowBindingCodec.sign_auth_app_phase(payload) if kind == "sign_in"

      verifier.generate(payload, purpose: PURPOSE)
    end

    def decode(token)
      return unless token.is_a?(String) && token.bytesize.between?(1, MAX_LENGTH)

      payload = SignInFlowBindingCodec.verify_auth_app_phase(token)
      return decode_payload(payload, "sign_in") if payload

      decode_payload(verifier.verified(token, purpose: PURPOSE), "sign_up")
    rescue ActiveSupport::MessageVerifier::InvalidSignature, JSON::ParserError
      nil
    end

    def identifies?(binding, flow)
      kind, = flow_context(flow)
      binding && binding.kind == kind && binding.flow_public_id == flow.public_id
    end

    def current?(binding, flow, phase:)
      _, generation = flow_context(flow)
      identifies?(binding, flow) && binding.phase == phase && binding.phase == flow.step &&
        binding.generation == generation && binding.expires_at == flow.expires_at.to_i
    end

    private

    def decode_payload(payload, kind)
      return unless payload.is_a?(Hash)

      binding = Binding.new(*payload.values_at(*KEYS.values))
      binding if binding.kind == kind && valid?(binding)
    end

    KEYS = {
      "kind" => "k",
      "surface" => "s",
      "flow_public_id" => "f",
      "phase" => "p",
      "generation" => "g",
      "expires_at" => "e",
    }.freeze
    private_constant :KEYS

    def flow_context(flow)
      case flow
      when ClientSignInFlow then ["sign_in", flow.step_version]
      when ClientSignUpFlow then ["sign_up", flow.checkpoint_version]
      else raise ArgumentError, "unsupported Auth App sign flow"
      end
    end

    def verifier = Rails.application.message_verifier(PURPOSE)

    def valid?(binding)
      KINDS.include?(binding.kind) && binding.surface == "app" &&
        binding.flow_public_id.is_a?(String) && binding.flow_public_id.present? &&
        binding.phase.is_a?(String) && binding.phase.present? &&
        binding.generation.is_a?(Integer) && binding.generation >= 0 &&
        binding.expires_at.is_a?(Integer) && binding.expires_at.positive?
    end
  end
end
