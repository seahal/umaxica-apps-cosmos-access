# frozen_string_literal: true

# Replay the migration-owned catalog without changing existing policy settings or IDs.
ChronicleRecord.lease_connection.execute(<<~SQL.squish)
  INSERT INTO chronicle_retention_policies (code, name, duration_days, permanent, created_at, updated_at)
  VALUES ('compliance', 'Compliance', 365, false, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP),
         ('security', 'Security', 365, false, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
  ON CONFLICT (code) DO NOTHING
SQL
