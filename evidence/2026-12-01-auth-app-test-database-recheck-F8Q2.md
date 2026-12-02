# Auth App test database availability recheck

HEAD: `74fb23889174d30fb4ee2c61249a5975f142b777`.

The configured PostgreSQL socket returned. The first targeted Rails attempt
connected but reported that `test_op_base_org_db` did not exist. By the time
`direnv exec . env RAILS_ENV=test bin/rails db:create` ran, the configured
test databases already existed. No existing database was dropped or reset.
`direnv exec . env RAILS_ENV=test bin/rails db:test:prepare` passed, and the
full Rails run reached execution of 6226 tests. Test verdicts are separate
from this environment check.

The 12-worker full run reported PostgreSQL connection exhaustion
(`too many clients already`). It was still running at the last live
process check. This is not a clean verification result. A reduced-worker
run should only start once the current run has released its connections.

The failed parallel run was stopped without changing PostgreSQL settings.
A subsequent focused Rails run with `PARALLEL_WORKERS=1` finished with
49 tests, 740 assertions, and no failures or errors. It covered both
contact Sign Up methods, Email Sign In, histories, Passkey, Toggle,
cancellation, and the Admission claim races. A separate one-worker full
run was started after the focused run exited.
