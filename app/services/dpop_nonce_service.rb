# typed: false
# frozen_string_literal: true

class DpopNonceService
  def self.generate(resource_type: "client", jkt:, htm:, htu:, now: nil)
    DpopProofStateStore.for(resource_type).issue_nonce!(jkt:, htm:, htu:, now:)
  end

  def self.verify(nonce, resource_type: "client", jkt:, htm:, htu:, now: nil)
    DpopProofStateStore.for(resource_type).consume_nonce!(nonce, jkt:, htm:, htu:, now:)
  end

  def self.usable?(nonce, resource_type: "client", jkt:, htm:, htu:, now: nil)
    DpopProofStateStore.for(resource_type).nonce_usable?(nonce, jkt:, htm:, htu:, now:)
  end
  public_class_method :generate, :verify, :usable?
end
