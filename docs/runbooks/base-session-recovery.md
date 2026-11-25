# Recover Base sessions after an untrusted database promotion

Use this procedure when a database promotion, backup restore, or inconsistent clock leaves the
continuity of Visa stop records or Base session tombstones unproven. Apply it to the affected realm
and leave the other realm available when its writer and stop history can be verified independently.
See the
[bounded sign-out decision](../../adr/first-party-sign-out-op-commit-and-backchannel-logout-for-separated-rp-stores.md#base-app-and-org-bounded-sign-out-2026-11-20).

## Close the affected surfaces

1. Block requests to the affected Auth, Visa and Base hosts at ingress, including direct and
   internal ingress for the same paths. Drain in-flight requests and pause workers that can create
   or renew authority in the affected realm. Keep the block on while checking the new writer.
2. Use the FQDN availability switches as a second denial point. In the deployed Rails console,
   disable the flags in the affected row. Verify the denial against every serving worker. If the
   flag store's state is uncertain, keep ingress closed while repairing it.

   | Realm | Access                                                       | Governance                    |
   | ----- | ------------------------------------------------------------ | ----------------------------- |
   | App   | `fqdn_available_auth_service`, `fqdn_available_visa_service` | `fqdn_available_base_service` |
   | Org   | `fqdn_available_auth_staff`, `fqdn_available_visa_staff`     | `fqdn_available_base_staff`   |

   For example, in the Access console for App, run `Flipper.disable(:fqdn_available_auth_service)`
   and `Flipper.disable(:fqdn_available_visa_service)`. In Governance run
   `Flipper.disable(:fqdn_available_base_service)`.

## Fence the old sessions

Verify the promoted writer and its clock against the deployment's authoritative time source. Record
the incident reference and the last trusted writer position. If both systems prove continuity of the
relevant stop and tombstone records, confirm the stop against both writers before reopening.
Otherwise apply all of the following while ingress remains closed.

1. In Access, select `ClientToken` and `OpAppGrant` for App, or `OperatorToken` and `OpOrgGrant` for
   Org. On the realm writer, enumerate the current roots. Apply `OpAuthorityStopCommitter.stop_root`
   to each usable root with `cause: "administrative"`, its `subject_public_id` as
   `principal_public_id`, and the incident reference as `authority_evidence_ref`. This commits the
   root stop and its grant revocations together. Verify zero usable roots and zero active grants
   remain on the affected writer. An unexplained remaining grant keeps ingress closed.

   App example for the Access console. For Org use `OpBaseOrgRecord`, `OperatorToken`,
   `OperatorDeviceSession` and `OpOrgGrant` in place of the four App models.

   ```ruby
   incident_reference = "INC-REPLACE-ME"
   raise "Set the incident reference" if incident_reference == "INC-REPLACE-ME"

   OpBaseAppRecord.connected_to(role: :writing) do
     raise "Writer unavailable" unless OpBaseAppRecord.database_writer_available?

     roots = ClientToken.where(id: ClientDeviceSession.select(:current_refresh_token_id))
     roots.currently_usable_at(ClientToken.database_now).find_each do |root|
       OpAuthorityStopCommitter.stop_root(
         root: root,
         cause: "administrative",
         principal_public_id: root.subject_public_id,
         authority_evidence_ref: incident_reference,
       )
     end
     raise "Usable Visa roots remain" if roots.currently_usable_at(ClientToken.database_now).exists?
     raise "Active Visa grants remain" if OpAppGrant.where(revoked_at: nil).find_each.any?(&:active?)
   end
   ```

2. In Governance, select `RpBaseAppOpSessionBinding` or `RpBaseOrgOpSessionBinding` on the matching
   writer. Apply `RpCellSessionRevoker.record_inactive!` to each unrevoked binding for the affected
   Base client. This atomically writes the sid tombstone and revokes the local sessions. Verify zero
   unrevoked bindings with active local sessions. Do this even if Access queued notifications.

   App example for the Governance console. For Org use `RpBaseOrgRecord`,
   `RpBaseOrgOpSessionBinding`, and `base-org-ww`.

   ```ruby
   RpBaseAppRecord.connected_to(role: :writing) do
     raise "Writer unavailable" unless RpBaseAppRecord.database_writer_available?

     bindings = RpBaseAppOpSessionBinding.where(client_id: "base-app-ww", revoked_at: nil)
     bindings.find_each { |binding| RpCellSessionRevoker.record_inactive!(binding) }
     raise "Unrevoked Base bindings remain" if bindings.exists?
   end
   ```

3. Fence unfinished ceremonies. While creation is paused, inspect the writer deadlines for
   outstanding PAR, authorization transactions and codes, Auth admissions, and Base login attempts.
   Keep the gates closed until all artifacts capable of creating an old session have expired on a
   trusted clock, or until their owning lifecycle transitions have durably invalidated them. When
   Valkey admission-consumption continuity is uncertain, include every live admission that could
   have been replayed. Avoid treating cache expiry alone as proof of a durable root stop.

Record counts and the outcomes of the checks. Keep browser cookies, session identifiers, codes,
tokens and personal data out of incident evidence. If any step fails, leave the affected ingress
closed and resume on the same verified writer. Durable stops are final. A subsequent attempt uses
the same incident reference and skips rows already verified as inactive.

## Reopen and verify

1. Keep normal ingress closed. With only the required verification traffic allowed through a
   restricted staging or operator ingress, restore the affected FQDN availability flags and resume
   the workers needed for verification. Confirm that old Base sessions cannot access a protected
   browser page or API write and that old Visa sessions cannot complete silent login. Verify a new
   interactive authentication creates a new usable Base session in every affected realm. If a check
   fails, close the application gates again and keep normal ingress closed.
2. Resume any remaining drained workers and reopen normal ingress. Monitor status-check errors,
   session issuance and stopped-session denials.
3. For the release rehearsal, stop a test root immediately after a positive Base check, suppress
   that root's notification in the isolated environment, and isolate Visa while promoting the test
   writer. Measure elapsed time independently of either database. Check protected browser reads and
   API writes on each worker before the confirmation deadline, at expiry and through stop plus 330
   seconds. No protected admission may succeed at or after the 330-second bound. Reopening with an
   unproven stop history must require fresh authentication. Record status codes and elapsed times in
   `evidence/`.
