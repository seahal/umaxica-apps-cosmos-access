# frozen_string_literal: true

class AddGovernanceReferencesToOpChronicles < ActiveRecord::Migration[8.2]
  TABLES = %i(client_chronicles operator_chronicles).freeze
  REFERENCES = %w(subject actor).freeze

  def up
    TABLES.each do |table|
      REFERENCES.each do |reference|
        add_column(table, "#{reference}_reference_kind", :integer, limit: 2, default: 0, null: false)
        add_column(table, "#{reference}_public_id", :string, limit: 255, default: "", null: false)
        add_check_constraint(
          table, reference_check(reference),
          name: "#{table}_#{reference}_reference_check", validate: false,
        )
      end
    end
  end

  def down
    TABLES.each do |table|
      # Dropping the check takes a table lock through the end of the migration.
      # Check for retained references under that lock before removing any columns.
      REFERENCES.each do |reference|
        remove_check_constraint(table, name: "#{table}_#{reference}_reference_check")
      end
      retained = connection.select_value(<<~SQL.squish)
        SELECT EXISTS (
          SELECT 1 FROM #{connection.quote_table_name(table)}
          WHERE subject_reference_kind = 1 OR actor_reference_kind = 1
        )
      SQL
      raise ActiveRecord::IrreversibleMigration, "#{table} retains Governance audit references" if retained

      REFERENCES.each do |reference|
        remove_column(table, "#{reference}_public_id")
        remove_column(table, "#{reference}_reference_kind")
      end
    end
  end

  private

  def reference_check(reference)
    <<~SQL.squish
      (#{reference}_reference_kind = 0 AND #{reference}_public_id = '')
      OR (#{reference}_reference_kind = 1 AND #{reference}_id = 0
          AND #{reference}_public_id ~ '[^[:space:]]')
    SQL
  end
end
