# frozen_string_literal: true

require "test_helper"

class OidcRealmNormalizationTest < ActiveSupport::TestCase
  self.fixture_table_names = []

  test "normalization accepts each registered realm and its aliases" do
    { "client" => "client", "operator" => "operator", "staff" => "operator" }.each do |input, expected|
      assert_equal expected, OidcSubject.normalize_resource_type(input)
    end
  end

  test "normalization rejects missing empty and unknown realms" do
    [nil, "", false, 0, "unknown", "visitor", "customer"].each do |input|
      assert_raises(ArgumentError) { OidcSubject.normalize_resource_type(input) }
    end
  end

  test "subject requires an explicit realm even when its public ID is present" do
    resource = OpenStruct.new(public_id: "client-reference")

    assert_raises(ArgumentError) { OidcSubject.for(resource) }
  end

  test "subject is the unprefixed public identifier in every realm" do
    resource = OpenStruct.new(public_id: PublicId.generate)

    assert_equal resource.public_id, OidcSubject.for(resource, resource_type: "client")
    assert_equal resource.public_id, OidcSubject.public_id_from(resource.public_id, resource_type: "client")
  end

  test "audience lookup rejects missing empty and unknown realms" do
    [nil, "", false, 0, "unknown", "visitor", "customer"].each do |input|
      assert_raises(ArgumentError) { OidcClientRegistry.audiences_for_resource_type(input) }
    end
  end

  test "an explicitly invalid realm is rejected" do
    resource = OpenStruct.new(public_id: PublicId.generate)

    assert_raises(ArgumentError) { OidcSubject.for(resource, resource_type: false) }
  end
end
