# typed: false
# frozen_string_literal: true

class DpopProofStateStore
  def self.for(resource_type)
    case resource_type.to_s
    when "operator" then OperatorDpopProofState
    when "client" then ClientDpopProofState
    else raise ArgumentError, "unsupported DPoP resource type: #{resource_type.inspect}"
    end
  end
  public_class_method :for
end
