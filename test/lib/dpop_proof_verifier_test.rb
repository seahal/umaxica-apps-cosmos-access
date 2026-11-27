# typed: false
# frozen_string_literal: true

require "test_helper"
# require "helpers/global_test_support"

module Dpop
  class ProofVerifierTest < ActiveSupport::TestCase
    setup do
      ClientDpopProofState.delete_all
    end

    def generate_proof_jwk
      rsa = self.class.instance_variable_get(:@test_rsa_key)
      unless rsa
        rsa = OpenSSL::PKey::RSA.generate(3072)
        self.class.instance_variable_set(:@test_rsa_key, rsa)
      end
      [rsa, JWT::JWK.new(rsa.public_key).export]
    end

    def build_proof(private_key, jwk, method:, uri:, iat: Time.current.to_i, ath: nil, jti: SecureRandom.uuid,
                    nonce: nil)
      payload = { "htm" => method, "htu" => uri, "iat" => iat, "jti" => jti }
      payload["ath"] = ath if ath.present?
      payload["nonce"] = nonce if nonce.present?
      JWT.encode(payload, private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk })
    end

    test "valid proof returns success" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api")

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_predicate result, :valid?
      assert_nil result.error
      assert_predicate result.jkt, :present?
    end

    test "missing proof returns error" do
      result = DpopProofVerifier.new(
        proof_jwt: nil,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "missing_proof", result.error
    end

    test "malformed proof returns error" do
      result = DpopProofVerifier.new(
        proof_jwt: "not.a.jwt",
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "malformed_proof", result.error
    end

    test "invalid typ returns error" do
      private_key, jwk = generate_proof_jwk
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, private_key, "PS256", { "typ" => "jwt", "jwk" => jwk })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "invalid_typ", result.error
    end

    test "unsupported alg returns error" do
      rsa = OpenSSL::PKey::RSA.generate(2048)
      jwk = JWT::JWK.new(rsa.public_key).export
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, rsa, "RS256", { "typ" => "dpop+jwt", "jwk" => jwk })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "unsupported_alg", result.error
    end

    test "case-variant supported alg returns error" do
      private_key, jwk = generate_proof_jwk
      payload = { "htm" => "GET",
                  "htu" => "http://example.com/api",
                  "iat" => Time.current.to_i,
                  "jti" => SecureRandom.uuid, }
      proof = JWT.encode(payload, private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk, "alg" => "pS256" })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "unsupported_alg", result.error
    end

    test "missing jwk returns error" do
      private_key, = generate_proof_jwk
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, private_key, "PS256", { "typ" => "dpop+jwt" })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "missing_jwk", result.error
    end

    test "private key in jwk returns error" do
      private_key, jwk = generate_proof_jwk
      jwk["d"] = "private"
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "private_key_in_jwk", result.error
    end

    test "htm mismatch returns error" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "POST", uri: "http://example.com/api")

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "htm_mismatch", result.error
    end

    test "htu mismatch returns error" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/other")

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "htu_mismatch", result.error
    end

    test "iat out of window returns error" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", iat: Time.current.to_i - 120)

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "iat_out_of_window", result.error
    end

    test "iat accepts sixty seconds past and thirty seconds future but rejects the next second" do
      private_key, jwk = generate_proof_jwk
      now = Time.current.change(usec: 0)

      travel_to(now) do
        [-60, 30].each do |offset|
          proof = build_proof(
            private_key, jwk, method: "GET", uri: "http://example.com/api", iat: now.to_i + offset,
          )
          result = DpopProofVerifier.new(
            proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
          ).call

          assert_predicate result, :valid?, "offset #{offset}"
        end

        [-61, 31].each do |offset|
          proof = build_proof(
            private_key, jwk, method: "GET", uri: "http://example.com/api", iat: now.to_i + offset,
          )
          result = DpopProofVerifier.new(
            proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
          ).call

          assert_equal "iat_out_of_window", result.error, "offset #{offset}"
        end
      end
    end

    test "PS256 DPoP accepts a 2048-bit RSA key and the optional sig and PS256 JWK attributes" do
      rsa = OpenSSL::PKey::RSA.generate(2048)
      jwk = JWT::JWK.new(rsa.public_key).export.stringify_keys.merge("use" => "sig", "alg" => "PS256")
      proof = JWT.encode(
        { "htm" => "GET",
          "htu" => "http://example.com/api",
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid, },
        rsa, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
      )

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_predicate result, :valid?
    end

    test "PS256 DPoP rejects RSA public JWKs below the 2048-bit minimum" do
      [2047, 1024].each do |bits|
        weak_key = OpenSSL::PKey::RSA.generate(bits)
        signing_key = OpenSSL::PKey::RSA.generate(2048)
        jwk = JWT::JWK.new(weak_key.public_key).export.stringify_keys
        proof = JWT.encode(
          { "htm" => "GET",
            "htu" => "http://example.com/api",
            "iat" => Time.current.to_i,
            "jti" => SecureRandom.uuid, },
          signing_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
        )

        result = DpopProofVerifier.new(
          proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
        ).call

        assert_equal "invalid_jwk", result.error, "#{bits}-bit RSA keys are below the 2048-bit minimum"
      end
    end

    test "DPoP rejects public RSA JWK use and alg values outside sig and PS256" do
      rsa = OpenSSL::PKey::RSA.generate(2048)
      base_jwk = JWT::JWK.new(rsa.public_key).export.stringify_keys

      [{ "use" => "enc" }, { "alg" => "RS256" }].each do |attribute|
        jwk = base_jwk.merge(attribute)
        proof = JWT.encode(
          { "htm" => "GET",
            "htu" => "http://example.com/api",
            "iat" => Time.current.to_i,
            "jti" => SecureRandom.uuid, },
          rsa, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
        )

        result = DpopProofVerifier.new(
          proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
        ).call

        assert_equal "invalid_jwk", result.error, attribute.inspect
      end
    end

    test "DPoP rejects unknown public RSA JWK attributes" do
      rsa = OpenSSL::PKey::RSA.generate(2048)
      jwk = JWT::JWK.new(rsa.public_key).export.stringify_keys.merge("key_ops" => ["verify"])
      proof = JWT.encode(
        { "htm" => "GET",
          "htu" => "http://example.com/api",
          "iat" => Time.current.to_i,
          "jti" => SecureRandom.uuid, },
        rsa, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk },
      )

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_equal "invalid_jwk", result.error
    end

    # RFC 9449 section 4.3 check 9 compares htu with the request URI ignoring query and fragment;
    # credentials in the authority are never part of an HTTP request URI, so they stay refused.
    {
      "query" => "http://example.com/api?foo=bar",
      "fragment" => "http://example.com/api#frag",
      "query and fragment" => "http://example.com/api?foo=bar#frag",
    }.each do |label, htu|
      test "htu with a #{label} matches the request URI without it" do
        private_key, jwk = generate_proof_jwk
        proof = build_proof(private_key, jwk, method: "GET", uri: htu)

        result = DpopProofVerifier.new(
          proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
        ).call

        assert_predicate result, :valid?
      end
    end

    test "htu with userinfo is refused" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://user@example.com/api")

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_equal "htu_mismatch", result.error
    end

    test "htu whose path differs only after the query is stripped still mismatches" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/other?foo=bar")

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_equal "htu_mismatch", result.error
    end

    # RFC 3986 sections 6.2.2.1 and 6.2.3: scheme and host are case-insensitive; the path is not.
    test "htu scheme and host compare case-insensitively" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "HTTP://EXAMPLE.com/api")

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_predicate result, :valid?
    end

    test "htu path stays case-sensitive" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/API")

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_equal "htu_mismatch", result.error
    end

    # RFC 9449 sets no minimum jti length; uniqueness is enforced by replay detection.
    test "jti accepts one byte and two hundred fifty six bytes" do
      private_key, jwk = generate_proof_jwk
      [1, 15, 256].each do |size|
        proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", jti: "j" * size)

        result = DpopProofVerifier.new(
          proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
        ).call

        assert_predicate result, :valid?, "jti of #{size} bytes"
      end
    end

    test "an empty jti is still refused" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", jti: "")

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_equal "missing_jti", result.error
    end

    test "a short jti is still refused on replay" do
      private_key, jwk = generate_proof_jwk
      jti = "short-jti"
      2.times.map do
        proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", jti:)
        DpopProofVerifier.new(
          proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api", record_jti: true,
        ).call
      end => [first, second]

      assert_predicate first, :valid?
      assert_equal "jti_replay", second.error
    end

    test "consume_nonce false accepts a live nonce without spending it" do
      private_key, jwk = generate_proof_jwk
      jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk.stringify_keys)
      nonce = DpopNonceService.generate(jkt:, htm: "GET", htu: "http://example.com/api")
      peek = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", nonce:)
      spend = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", nonce:)

      peeked = DpopProofVerifier.new(
        proof_jwt: peek, request_method: "GET", request_uri: "http://example.com/api",
        record_jti: false, consume_nonce: false,
      ).call
      spent = DpopProofVerifier.new(
        proof_jwt: spend, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_predicate peeked, :valid?
      assert_predicate spent, :valid?
    end

    test "consume_nonce false still reports an unknown nonce" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", nonce: "unknown-nonce")

      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
        record_jti: false, consume_nonce: false,
      ).call

      assert_equal "nonce_invalid", result.error
    end

    test "DPoP refuses a jti larger than the configured limit" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", jti: "x" * 257)
      result = DpopProofVerifier.new(
        proof_jwt: proof, request_method: "GET", request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "invalid_jti", result.error
    end

    test "missing jti fails" do
      private_key, jwk = generate_proof_jwk
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "missing_jti", result.error
    end

    test "ath mismatch returns error" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", ath: "wrong_ath")

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
        access_token: "real_access_token",
      ).call

      assert_not result.valid?
      assert_equal "ath_mismatch", result.error
    end

    test "ath match succeeds" do
      private_key, jwk = generate_proof_jwk
      access_token = "real_access_token"
      ath = JitSecurityJwtThumbprintCalculator.ath(access_token)
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", ath: ath)

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
        access_token: access_token,
      ).call

      assert_predicate result, :valid?
    end

    test "nonce match succeeds and consumes nonce" do
      private_key, jwk = generate_proof_jwk
      jkt = JitSecurityJwtThumbprintCalculator.calculate(jwk)
      nonce = DpopNonceService.generate(
        jkt: jkt, htm: "GET", htu: "http://example.com/api",
      )
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", nonce: nonce)

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_predicate result, :valid?
      assert_not DpopNonceService.verify(
        nonce, jkt: jkt, htm: "GET", htu: "http://example.com/api",
      )
    end

    test "unknown nonce fails" do
      private_key, jwk = generate_proof_jwk
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", nonce: "missing")

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "nonce_invalid", result.error
    end

    test "record_jti true persists jti and detects replay" do
      private_key, jwk = generate_proof_jwk
      jti = SecureRandom.uuid
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", jti: jti)

      first = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_predicate first, :valid?
      assert_equal 1, ClientDpopProofState.where(jti: jti).count

      replay = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not replay.valid?
      assert_equal "jti_replay", replay.error
    end

    test "record_jti false is stateless and does not persist or flag replay" do
      private_key, jwk = generate_proof_jwk
      jti = SecureRandom.uuid
      proof = build_proof(private_key, jwk, method: "GET", uri: "http://example.com/api", jti: jti)

      assert_no_difference -> { ClientDpopProofState.count } do
        first = DpopProofVerifier.new(
          proof_jwt: proof,
          request_method: "GET",
          request_uri: "http://example.com/api",
          record_jti: false,
        ).call

        assert_predicate first, :valid?

        # Same proof again still validates because uniqueness is not tracked.
        second = DpopProofVerifier.new(
          proof_jwt: proof,
          request_method: "GET",
          request_uri: "http://example.com/api",
          record_jti: false,
        ).call

        assert_predicate second, :valid?
      end
    end

    test "record_jti false still requires jti claim" do
      private_key, jwk = generate_proof_jwk
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, private_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
        record_jti: false,
      ).call

      assert_not result.valid?
      assert_equal "missing_jti", result.error
    end

    test "invalid signature returns error" do
      _, jwk = generate_proof_jwk
      other_key = OpenSSL::PKey::RSA.generate(3072)
      payload = { "htm" => "GET", "htu" => "http://example.com/api", "iat" => Time.current.to_i }
      proof = JWT.encode(payload, other_key, "PS256", { "typ" => "dpop+jwt", "jwk" => jwk })

      result = DpopProofVerifier.new(
        proof_jwt: proof,
        request_method: "GET",
        request_uri: "http://example.com/api",
      ).call

      assert_not result.valid?
      assert_equal "invalid_signature", result.error
    end
  end
end
