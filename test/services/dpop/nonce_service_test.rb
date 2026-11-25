# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

module Dpop
  class NonceServiceTest < ActiveSupport::TestCase
    NONCE_SCOPE = { jkt: "abc123", htm: "POST", htu: "https://visa.example.test/oauth/par" }.freeze

    setup do
      ClientDpopProofState.delete_all
    end

    test "generate creates a unique nonce" do
      nonce1 = DpopNonceService.generate(**NONCE_SCOPE)
      nonce2 = DpopNonceService.generate(**NONCE_SCOPE)

      assert_predicate nonce1, :present?
      assert_predicate nonce2, :present?
      assert_not_equal nonce1, nonce2
    end

    test "verify returns true for a generated nonce" do
      nonce = DpopNonceService.generate(**NONCE_SCOPE)

      assert DpopNonceService.verify(nonce, **NONCE_SCOPE)
    end

    test "verify returns false for an unknown nonce" do
      assert_not DpopNonceService.verify("unknown_nonce", **NONCE_SCOPE)
    end

    test "verify returns false for blank nonce" do
      assert_not DpopNonceService.verify("", **NONCE_SCOPE)
      assert_not DpopNonceService.verify(nil, **NONCE_SCOPE)
    end

    test "nonce is single use" do
      nonce = DpopNonceService.generate(**NONCE_SCOPE)

      assert DpopNonceService.verify(nonce, **NONCE_SCOPE)
      assert_not DpopNonceService.verify(nonce, **NONCE_SCOPE)
    end

    test "nonce is bound to its endpoint and sender key" do
      nonce = DpopNonceService.generate(**NONCE_SCOPE)

      assert_not DpopNonceService.verify(nonce, **NONCE_SCOPE.merge(jkt: "other-key"))
      assert_not DpopNonceService.verify(nonce, **NONCE_SCOPE.merge(htu: "https://visa.example.test/oauth/token"))
      assert DpopNonceService.verify(nonce, **NONCE_SCOPE)
    end

    test "nonce lifetime is sixty seconds" do
      now = ClientDpopProofState.database_now
      nonce_at_59 = DpopNonceService.generate(**NONCE_SCOPE, now: now)
      nonce_at_60 = DpopNonceService.generate(**NONCE_SCOPE, now: now)

      assert DpopNonceService.verify(nonce_at_59, **NONCE_SCOPE, now: now + 59.seconds)
      assert_not DpopNonceService.verify(nonce_at_60, **NONCE_SCOPE, now: now + 60.seconds)
    end
  end
end
