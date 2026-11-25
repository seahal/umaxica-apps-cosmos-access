# typed: false
# frozen_string_literal: true

require "test_helper"

class SignEntryAvailabilityResolverTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  class StubFlipper
    def initialize(values)
      @values = values
    end

    def enabled?(feature)
      @values.fetch(feature, false)
    end
  end

  test "every registered pair maps explicit true to ALLOWED" do
    SignEntryAvailabilityResolver::ENTRY_FLAGS.each do |(surface, flow), feature|
      state = SignEntryAvailabilityResolver.call(
        surface:, flow:, flipper: StubFlipper.new(feature => true),
      )

      assert_equal SignEntryAvailabilityStateValue::ALLOWED, state.state
      assert_predicate state, :available?
    end
  end

  test "false and unwritten availability are BLOCKED" do
    %w(app org).product(%w(sign_in sign_up)).each do |surface, flow|
      state = SignEntryAvailabilityResolver.call(
        surface:, flow:, flipper: StubFlipper.new({}),
      )

      assert_equal SignEntryAvailabilityStateValue::BLOCKED, state.state
      assert_predicate state, :blocked?
    end
  end

  test "an unknown surface or flow is rejected" do
    %w(sign_in sign_up).each do |flow|
      assert_raises(ArgumentError) do
        SignEntryAvailabilityResolver.call(surface: "com", flow: flow, flipper: StubFlipper.new({}))
      end
    end

    assert_raises(ArgumentError) do
      SignEntryAvailabilityResolver.call(surface: "net", flow: "sign_in", flipper: StubFlipper.new({}))
    end

    assert_raises(ArgumentError) do
      SignEntryAvailabilityResolver.call(surface: "app", flow: "ticket", flipper: StubFlipper.new({}))
    end
  end

  test "a flag store database failure fails closed" do
    state =
      FeatureFlags.stub(:enabled?, ->(*) { raise ActiveRecord::ConnectionNotEstablished }) do
        SignEntryAvailabilityResolver.call(surface: "app", flow: "sign_in")
      end

    assert_predicate state, :blocked?
  end
end
