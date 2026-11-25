# typed: false
# frozen_string_literal: true

require "test_helper"

module Webauthn
  class ChallengeStoreTest < ActiveSupport::TestCase
    APP_BINDING = {
      surface: :app,
      rp_id: "auth.umaxica.app",
      origin: "https://auth.umaxica.app",
      actor_global_key: "client:1",
    }.freeze

    setup do
      @session = {}
      @store = Webauthn::ChallengeStore.new(@session)
    end

    test "issue and consume round-trips the challenge with full binding and removes empty container" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      assert_equal "raw-challenge", @store.consume!(id, purpose: :authentication, **APP_BINDING)
      assert_not @session.key?(Webauthn::ChallengeStore::SESSION_KEY)
    end

    test "discard removes the active challenge idempotently and removes empty container" do
      discarded = @store.issue!(challenge: "discarded", purpose: :authentication, **APP_BINDING)

      @store.discard(discarded)
      @store.discard(discarded)
      @store.discard("")

      assert_not @session.key?(Webauthn::ChallengeStore::SESSION_KEY)
    end

    test "a challenge is one-time use" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)
      @store.consume!(id, purpose: :authentication, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING)
      end
    end

    test "the App FAPI ledger refuses a replay from a second copy of the browser session" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, durable: true, **APP_BINDING)
      copied_session = @session.deep_dup
      other_store = Webauthn::ChallengeStore.new(copied_session)

      assert_raises(Webauthn::ChallengeStore::ChallengeBindingMismatchError) do
        other_store.consume_app_fapi!(id, purpose: :authentication, **APP_BINDING.merge(actor_global_key: "client:2"))
      end
      assert_equal "raw-challenge", @store.consume_app_fapi!(id, purpose: :authentication, **APP_BINDING)
      assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
        other_store.consume_app_fapi!(id, purpose: :authentication, **APP_BINDING)
      end
    end

    test "App sign-in consumes the selected identity fixed at issuance" do
      id = @store.issue!(
        challenge: "raw-challenge", purpose: :authentication, durable: true,
        selected_identity_key: "app:subject-a", **APP_BINDING,
      )

      consumed = @store.consume_fapi!(
        id, purpose: :authentication, require_selected_identity: true, **APP_BINDING,
      )

      assert_equal "raw-challenge", consumed.challenge
      assert_equal "app:subject-a", consumed.selected_identity_key
    end

    test "a replacement App challenge does not retarget the previous challenge" do
      first = @store.issue!(
        challenge: "first", purpose: :authentication, durable: true,
        selected_identity_key: "app:subject-a", **APP_BINDING,
      )
      second = @store.issue!(
        challenge: "second", purpose: :authentication, durable: true,
        selected_identity_key: "app:subject-b", **APP_BINDING,
      )

      assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
        @store.consume_fapi!(first, purpose: :authentication, require_selected_identity: true, **APP_BINDING)
      end
      consumed = @store.consume_fapi!(
        second, purpose: :authentication, require_selected_identity: true, **APP_BINDING,
      )

      assert_equal "second", consumed.challenge
      assert_equal "app:subject-b", consumed.selected_identity_key
    end

    test "Org rejects a copied-cookie replay without writing an App receipt" do
      binding = APP_BINDING.merge(surface: :org, actor_global_key: "org:1")
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, durable: true, **binding)
      copy = Webauthn::ChallengeStore.new(@session.deep_dup)

      assert_no_difference("SecurityConsumedJti.count") do
        assert_equal "raw-challenge", @store.consume_fapi!(id, purpose: :authentication, **binding)
        assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
          copy.consume_fapi!(id, purpose: :authentication, **binding)
        end
      end
    end

    test "pre-cutover browser challenges cannot be claimed by the App FAPI path" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
        @store.consume_app_fapi!(id, purpose: :authentication, **APP_BINDING)
      end
    end

    test "an expired challenge is rejected" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      travel Webauthn::ChallengeStore::TTL + 1.second do
        assert_raises(Webauthn::ChallengeStore::ChallengeExpiredError) do
          @store.consume!(id, purpose: :authentication, **APP_BINDING)
        end
      end
    end

    # The stored deadline is an integer Unix second; one second is its nearest representable neighbor.
    test "bound consumption accepts before expiry and rejects at and after expiry without replay" do
      issued_at = Time.utc(2026, 10, 4, 4, 0, 0)
      [-1, 0, 1].each do |offset|
        store = Webauthn::ChallengeStore.new({})
        id = nil
        travel_to issued_at do
          id = store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)
        end
        travel_to issued_at + Webauthn::ChallengeStore::TTL + offset.seconds do
          if offset.negative?
            assert_equal "raw-challenge", store.consume!(id, purpose: :authentication, **APP_BINDING)
          else
            assert_raises(Webauthn::ChallengeStore::ChallengeExpiredError) do
              store.consume!(id, purpose: :authentication, **APP_BINDING)
            end
          end
          assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
            store.consume!(id, purpose: :authentication, **APP_BINDING)
          end
        end
      end
    end

    test "actor-returning consumption rejects exactly at its integer deadline and afterward" do
      issued_at = Time.utc(2026, 10, 4, 4, 0, 0)
      [-1, 0, 1].each do |offset|
        store = Webauthn::ChallengeStore.new({})
        id = nil
        travel_to issued_at do
          id = store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)
        end
        travel_to issued_at + Webauthn::ChallengeStore::TTL + offset.seconds do
          if offset.negative?
            consumed = store.consume_with_actor!(id, purpose: :authentication, **APP_BINDING.except(:actor_global_key))

            assert_equal "raw-challenge", consumed.challenge
            assert_equal "client:1", consumed.actor_global_key
          else
            assert_raises(Webauthn::ChallengeStore::ChallengeExpiredError) do
              store.consume_with_actor!(id, purpose: :authentication, **APP_BINDING.except(:actor_global_key))
            end
          end
          assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
            store.consume_with_actor!(id, purpose: :authentication, **APP_BINDING.except(:actor_global_key))
          end
        end
      end
    end

    # Purposes are separate namespaces, not labels. Every ordered pair is checked
    # rather than a sample, so adding a purpose without deciding what it may be
    # confused with fails here.
    test "no challenge issued for one purpose is usable under any other" do
      Webauthn::ChallengeStore::PURPOSES.each do |issued|
        Webauthn::ChallengeStore::PURPOSES.each do |consumed|
          next if issued == consumed

          id = @store.issue!(challenge: "raw-challenge", purpose: issued, **APP_BINDING)

          assert_raises(
            Webauthn::ChallengeStore::ChallengePurposeMismatchError,
            "a #{issued} challenge was accepted by the #{consumed} verifier",
          ) do
            @store.consume!(id, purpose: consumed, **APP_BINDING)
          end

          id = @store.issue!(challenge: "raw-challenge", purpose: issued, **APP_BINDING)

          assert_raises(
            Webauthn::ChallengeStore::ChallengePurposeMismatchError,
            "a #{issued} challenge was accepted by the actor-returning #{consumed} verifier",
          ) do
            @store.consume_with_actor!(id, purpose: consumed, **APP_BINDING.except(:actor_global_key))
          end
        end
      end
    end

    test "purpose mismatch is rejected and consumes the challenge" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :registration, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengePurposeMismatchError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING)
      end
      assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
        @store.consume!(id, purpose: :registration, **APP_BINDING)
      end
    end

    test "surface mismatch is rejected" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengeBindingMismatchError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING.merge(surface: :org))
      end
    end

    test "rp_id mismatch is rejected" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengeBindingMismatchError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING.merge(rp_id: "auth.umaxica.com"))
      end
    end

    test "origin mismatch including port is rejected" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengeBindingMismatchError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING.merge(origin: "https://auth.umaxica.app:8443"))
      end
    end

    test "actor mismatch is rejected" do
      id = @store.issue!(challenge: "raw-challenge", purpose: :authentication, **APP_BINDING)

      assert_raises(Webauthn::ChallengeStore::ChallengeBindingMismatchError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING.merge(actor_global_key: "client:2"))
      end
    end

    test "anonymous challenges bind to a nil actor and reject actor spoofing" do
      id = @store.issue!(
        challenge: "raw-challenge", purpose: :authentication,
        **APP_BINDING.merge(actor_global_key: nil),
      )

      assert_raises(Webauthn::ChallengeStore::ChallengeBindingMismatchError) do
        @store.consume!(id, purpose: :authentication, **APP_BINDING)
      end
    end

    test "issuing a new challenge replaces the previous challenge instead of stacking" do
      first = @store.issue!(challenge: "c0", purpose: :authentication, **APP_BINDING)
      second = @store.issue!(challenge: "c1", purpose: :authentication, **APP_BINDING)

      assert_equal 1, @session.fetch(Webauthn::ChallengeStore::SESSION_KEY).size
      assert_raises(Webauthn::ChallengeStore::ChallengeNotFoundError) do
        @store.consume!(first, purpose: :authentication, **APP_BINDING)
      end
      assert_equal "c1", @store.consume!(second, purpose: :authentication, **APP_BINDING)
      assert_not @session.key?(Webauthn::ChallengeStore::SESSION_KEY)
    end
  end
end
