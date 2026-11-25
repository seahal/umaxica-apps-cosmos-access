# frozen_string_literal: true

class ValidateAndIndexGovernanceReferencesOnOpChronicles < ActiveRecord::Migration[8.2]
  disable_ddl_transaction!

  TABLES = %i(client_chronicles operator_chronicles).freeze
  REFERENCES = %w(subject actor).freeze

  def up
    TABLES.each do |table|
      REFERENCES.each do |reference|
        validate_check_constraint(table, name: "#{table}_#{reference}_reference_check")
        index_name = "idx_#{table}_#{reference}_public_id"
        next if index_exists?(table, name: index_name, valid: true)

        if index_exists?(table, name: index_name, valid: false)
          remove_index(table, name: index_name, algorithm: :concurrently)
        end
        add_index(
          table, ["#{reference}_type", "#{reference}_public_id", :occurred_at],
          name: index_name,
          where: "#{reference}_reference_kind = 1", algorithm: :concurrently,
        )
      end
    end
  end

  def down
    TABLES.each do |table|
      REFERENCES.each do |reference|
        remove_index(table, name: "idx_#{table}_#{reference}_public_id", algorithm: :concurrently)
      end
    end
  end
end
