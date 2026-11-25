#!/bin/bash

set -euo pipefail

# pg_cron used to be installed only from /docker-entrypoint-initdb.d, which
# PostgreSQL's entrypoint runs only when it initializes an empty PGDATA. Apply
# the extension idempotently on every start so existing and fresh primary-data
# volumes converge without discarding the database.

: "${POSTGRES_USER:?POSTGRES_USER is required}"
: "${POSTGRES_DB:?POSTGRES_DB is required}"
POSTGRES_PASSWORD_VALUE="${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"

# The postgres OS account's home, not PGDATA: this file has to live on the
# container filesystem so it is rewritten from the secret on every start.
POSTGRES_HOME="/var/lib/postgresql"

wait_for_local_server() {
	# Crash recovery can replay several minutes of WAL after a host reboot.
	local attempts=600 attempt
	for ((attempt = 1; attempt <= attempts; attempt++)); do
		if PGPASSWORD="${POSTGRES_PASSWORD_VALUE}" pg_isready \
			-h 127.0.0.1 -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" >/dev/null 2>&1; then
			return 0
		fi
		sleep 1
	done
	echo "primary did not accept TCP connections within ${attempts}s" >&2
	return 1
}

ensure_pg_cron() {
	PGPASSWORD="${POSTGRES_PASSWORD_VALUE}" psql \
		-v ON_ERROR_STOP=1 \
		-h 127.0.0.1 \
		--username "${POSTGRES_USER}" \
		--dbname "${POSTGRES_DB}" <<-'EOSQL'
		CREATE EXTENSION IF NOT EXISTS pg_cron;
	EOSQL
}

# pg_cron's job-execution connections are ordinary TCP client connections to
# cron.host (default: localhost) authenticating as the job's owning role, not a
# privileged in-process call -- they go through the same scram-sha-256-only
# pg_hba.conf as any other client. Without a credential source, every scheduled
# job fails with "connection failed" even though the launcher itself runs fine.
# Local-only workaround: Aurora PostgreSQL does not expose OS-level file access,
# so this specific mechanism does not carry over and must be re-verified there.
write_cron_pgpass() {
	local pgpass="${POSTGRES_HOME}/.pgpass"
	printf '%s\n' "localhost:5432:${POSTGRES_DB}:${POSTGRES_USER}:${POSTGRES_PASSWORD_VALUE}" >"${pgpass}"
	chmod 600 "${pgpass}"
	chown postgres:postgres "${pgpass}"
}

{
	if wait_for_local_server && ensure_pg_cron; then
		echo "primary pg_cron extension is provisioned"
	else
		# Do not report a healthy primary when pg_cron provisioning failed.
		echo "FATAL: could not provision pg_cron; stopping the server" >&2
		kill -TERM 1 || true
	fi
} &

write_cron_pgpass

exec /usr/local/bin/docker-entrypoint.sh "$@"
