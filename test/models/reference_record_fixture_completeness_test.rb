# typed: false
# frozen_string_literal: true

require "test_helper"

# The test database is loaded from structure.sql, which carries no migration-inserted rows, so
# every fixed reference id must arrive through a fixture. A reference table added without one leaves
# its foreign keys unsatisfiable and fails thousands of unrelated tests with no pointer to the cause.
class ReferenceRecordFixtureCompletenessTest < ActiveSupport::TestCase
  # Reads the loaded fixture sets, not the table: a worker database keeps rows from earlier runs, so a
  # deleted fixture file would otherwise go unnoticed until a fresh CI database.
  test "every reference model's fixed ids are provided by fixtures" do
    Rails.application.eager_load!

    reference_models =
      ActiveRecord::Base.descendants.select do |model|
        !model.abstract_class? && model.include?(ReferenceRecord) && model.const_defined?(:DEFAULTS, false)
      end
    fixture_ids =
      @loaded_fixtures.each_value.with_object(Hash.new { |hash, key| hash[key] = [] }) do |fixture_set, ids|
        ids[fixture_set.model_class] |= fixture_set.fixtures.values.map { |fixture| fixture["id"].to_i }
      end
    missing =
      reference_models.filter_map do |model|
        absent = model::DEFAULTS - fixture_ids[model]
        "#{model.name} (#{model.table_name}): #{absent.sort.inspect}" if absent.any?
      end

    assert_operator reference_models.size, :>, 0
    assert_empty missing.sort,
                 "Reference ids without fixtures; add them under test/fixtures:\n#{missing.sort.join("\n")}"
  end
end
