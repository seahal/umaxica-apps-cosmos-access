# typed: false
# frozen_string_literal: true

# The result of one server-selected Sign In/Sign Up availability lookup.  The
# uppercase constants are deliberate: these are the two protocol states named
# by the Sign Entry Availability ADR, not a lifecycle enum or persisted status.
SignEntryAvailabilityStateValue =
  Data.define(:state, :surface, :flow) do
    def available? = state == self.class::ALLOWED

    def blocked? = state == self.class::BLOCKED
  end

SignEntryAvailabilityStateValue::ALLOWED = :ALLOWED
SignEntryAvailabilityStateValue::BLOCKED = :BLOCKED
