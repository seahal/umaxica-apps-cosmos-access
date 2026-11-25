# typed: false
# frozen_string_literal: true

require "test_helper"

class DpopProofStateStoreTest < ActiveSupport::TestCase
  test "selects the proof state store for each realm" do
    assert_equal OperatorDpopProofState, DpopProofStateStore.for("operator")
    assert_equal ClientDpopProofState, DpopProofStateStore.for("client")
  end

  test "refuses missing and unknown realms without selecting a proof state store" do
    [nil, "", "unknown"].each do |resource_type|
      assert_raises(ArgumentError) { DpopProofStateStore.for(resource_type) }
    end
  end
end
