# typed: false
# frozen_string_literal: true

require "test_helper"

# Small comparisons and derivations that decide whether a session is spared, an
# address is real, or a proof is trusted. Each
# has one arm that answers conservatively, and each conservative answer is the
# safe one: revoke rather than spare, refuse rather than trust, raise rather than
# guess.
class SessionIdentityHelperRefusalsTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  # A stored public key that is not usable JWK material is server-side state, not
  # a client-supplied proof, and is reported separately so operations does not
  # read data corruption as a hijack attempt.
  test "an unusable stored DBSC key is reported apart from an invalid proof" do
    challenge = Struct.new(:challenge, :expires_at).new("challenge", 1.minute.from_now)
    challenges = Minitest::Mock.new
    challenges.expect(:find_by, challenge, [], purpose: "renewal")
    record = Struct.new(:dbsc_session_id, :dbsc_public_key, :dbsc_challenges)
      .new("session-1", %({"kty":"oct","k":"c2VjcmV0"}), challenges)
    proof = JWT.encode(
      { "jti" => challenge.challenge, "aud" => "https://visa.example/dbsc", "iat" => Time.current.to_i },
      OpenSSL::PKey::EC.generate("prime256v1"), "ES256", { "typ" => "dbsc+jwt" },
    )

    result = DbscVerificationService.call(record: record, session_id: "session-1", proof: proof)
    challenges.verify

    assert_not result[:ok]
    assert_equal "invalid_public_key", result[:error_code]
  end

  test "a request missing the pieces a DBSC proof needs is refused by name" do
    {
      { record: nil, session_id: "s", proof: "p" } => "record_missing",
      { record: Object.new, session_id: "", proof: "p" } => "missing_session_id",
      { record: Object.new, session_id: "s", proof: "" } => "missing_proof",
    }.each do |arguments, expected|
      result = DbscVerificationService.new(**arguments).call

      assert_not result[:ok]
      assert_equal expected, result[:error_code]
    end
  end
end
