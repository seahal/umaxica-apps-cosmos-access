#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

stack_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
cockpit_root=$(cd -- "${1:?Pass the Cockpit checkout path}" && pwd -P)
stack_pids=()
registration_method=${2:-telephone}
registration_scenario=${3:-complete}
rails_mode=test
browser_environment=(RAILS_BROWSER_E2E=1)
if [[ $registration_method != telephone && $registration_method != email ]]; then
  printf 'Expected telephone or email\n' >&2
  exit 2
fi
if [[ $registration_method == email ]]; then
  registration_scenario=${4:-complete}
  rails_mode=development
  browser_environment=(-u RAILS_BROWSER_E2E)
  jump_root=$(cd -- "${3:?Pass the Jump checkout path for Email}" && pwd -P)
  auth_h1="$stack_root/config/credentials/development-base-app-h1-decryption-public.key"
  base_h1="$cockpit_root/config/credentials/development-base-app-h1-decryption.key"
  auth_public=$(openssl pkey -pubin -in "$auth_h1" -pubout </dev/null)
  base_public=$(openssl pkey -in "$base_h1" -pubout </dev/null)
  if [[ -z $auth_public || $auth_public != "$base_public" ]]; then
    printf 'The local H1 recipient key pair does not match\n' >&2
    exit 1
  fi
fi
stack_run=$(mktemp -d /tmp/registration-e2e.XXXXXX)
cleanup() {
  if (("${#stack_pids[@]}")); then
    kill -TERM "${stack_pids[@]}" 2>/dev/null || true
    wait "${stack_pids[@]}" 2>/dev/null || true
  fi
  # Only public material and the diagnostic logs remain.
  rm -f -- "$stack_run/key.pem"
  printf 'Local test logs: %s\n' "$stack_run"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

wait_ready() {
  local pid=$1 log=$2 message=$3
  for _ in {1..100}; do
    kill -0 "$pid" 2>/dev/null || return 1
    if rg --quiet --fixed-strings -- "$message" "$log"; then return 0; fi
    sleep 0.2
  done
  return 1
}

start_rails() {
  local realm=$1 checkout=$2
  (
    cd -- "$checkout"
    exec direnv exec . env -u RAILS_MASTER_KEY "${browser_environment[@]}" RAILS_ENV="$rails_mode" RACK_ENV="$rails_mode" \
      REGISTRATION_E2E_METHOD="$registration_method" SMS_PROVIDER=test \
      CACHE_NAMESPACE_SUFFIX="$(basename "$stack_run")" RATE_LIMIT_NAMESPACE_SUFFIX="$(basename "$stack_run")" \
      PARALLEL_WORKERS=1 UMAXICA_RUNTIME_ROLE=shared \
      VALKEY_NAMESPACE_RUN_ID="registration-e2e-$(basename "$stack_run")" VALKEY_NAMESPACE_WORKER_ID="$realm" \
      https_proxy=http://127.0.0.1:3293 http_proxy=http://127.0.0.1:3293 \
      HTTPS_PROXY=http://127.0.0.1:3293 HTTP_PROXY=http://127.0.0.1:3293 NO_PROXY= no_proxy= \
      SSL_CERT_FILE="$stack_run/cert.pem" bundle exec ruby "$stack_root/scripts/registration-e2e/server.rb" \
      "$realm" "$stack_run"
  ) >"$stack_run/$realm.log" 2>&1 &
  stack_pids+=("$!")
  wait_ready "$!" "$stack_run/$realm.log" "Registration Rails listener ready"
}

openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 1 -subj '/CN=Local Registration E2E' \
  -addext 'subjectAltName=DNS:auth.umaxica.app,DNS:visa.umaxica.app,DNS:www.umaxica.app,DNS:jump.umaxica.net' \
  -addext 'basicConstraints=critical,CA:TRUE' -keyout "$stack_run/key.pem" -out "$stack_run/cert.pem" \
  >"$stack_run/tls.log" 2>&1

cd -- "$stack_root"
node scripts/registration-e2e/gateway.mjs "$stack_run/cert.pem" "$stack_run/key.pem" "$registration_method" >"$stack_run/gateway.log" 2>&1 &
stack_pids+=("$!")
wait_ready "$!" "$stack_run/gateway.log" "Registration gateway ready"
if [[ $registration_method == email ]]; then
  "$jump_root/node_modules/.bin/esbuild" scripts/registration-e2e/jump.mjs --bundle --platform=node --format=esm \
    --alias:jump-app="$jump_root/src/index.ts" --alias:jump-signer="$jump_root/src/core/sign_outbound.ts" \
    --alias:jump-jose="$jump_root/node_modules/jose/dist/webapi/index.js" --outfile="$stack_run/jump.mjs" \
    >"$stack_run/build-jump.log" 2>&1
  node "$stack_run/jump.mjs" "$stack_run/cert.pem" >"$stack_run/jump.log" 2>&1 &
  stack_pids+=("$!")
  wait_ready "$!" "$stack_run/jump.log" "Registration Jump ready"
fi
start_rails cockpit "$cockpit_root"
curl --noproxy '' --proxy http://127.0.0.1:3293 --cacert "$stack_run/cert.pem" \
  --max-time 5 -fsS https://www.umaxica.app/.well-known/jwks.json -o "$stack_run/cockpit-public.jwks"
start_rails access "$stack_root"
node scripts/registration-e2e/browser.mjs "$stack_run/cert.pem" "$registration_method" "$registration_scenario" | tee "$stack_run/browser.log"
