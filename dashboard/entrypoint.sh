#!/bin/bash
# Start Next.js on loopback and Caddy in front of it with a password, and supervise both.
#
# Next.js has no login of its own, and the gate attaches LONGMEMORY_API_KEY to the dashboard's API
# calls once the password is accepted, so the dashboard URL is as powerful as the key.
set -euo pipefail

if [ -z "${LONGMEMORY_API_URL:-}" ]; then
  echo "LONGMEMORY_API_URL is empty; the dashboard needs the longmemory service's private URL" >&2
  exit 1
fi
if [ -z "${LONGMEMORY_API_KEY:-}" ]; then
  echo "LONGMEMORY_API_KEY is empty; it must match the longmemory service's key" >&2
  exit 1
fi
# The dashboard's proxy route accepts a bearer token only from this alphabet and answers 401 for
# anything else, which would look like an empty dashboard. The generated key always fits.
case "${LONGMEMORY_API_KEY}" in
  *[!A-Za-z0-9._~+/=-]*)
    echo "LONGMEMORY_API_KEY contains a character the dashboard cannot forward; use only" >&2
    echo "  letters, digits and . _ ~ + / = - (change it on the longmemory service, then redeploy both)" >&2
    exit 1
    ;;
esac
# Fail closed: without this password the dashboard would hand the API key's power to anyone.
if [ -z "${DASHBOARD_PASSWORD:-}" ] || [ "${#DASHBOARD_PASSWORD}" -lt 12 ]; then
  echo "DASHBOARD_PASSWORD is empty or shorter than 12 characters; refusing to serve the dashboard" >&2
  echo "  without a login. The template generates one; read it from this service's Variables tab." >&2
  exit 1
fi

# Hashed through stdin, newline-terminated (caddy hash-password fails with EOF otherwise), so the
# password never appears in argv. Next.js and Caddy are started after the unset, so neither has it.
DASHBOARD_PASSWORD_HASH="$(printf '%s\n' "${DASHBOARD_PASSWORD}" | caddy hash-password)"
unset DASHBOARD_PASSWORD
export DASHBOARD_PASSWORD_HASH
export DASHBOARD_USERNAME="${DASHBOARD_USERNAME:-admin}"
export DASHBOARD_INTERNAL_PORT="${DASHBOARD_INTERNAL_PORT:-3000}"
export PORT="${PORT:-8080}"
# Caddy runs unprivileged with admin and automatic HTTPS off; give it a writable home anyway.
export XDG_CONFIG_HOME=/tmp/caddy XDG_DATA_HOME=/tmp/caddy

# Next.js binds loopback only. -H and -p override the HOSTNAME and PORT that Railway injects. It
# runs without the API key: the gate adds it per request.
env -u LONGMEMORY_API_KEY node node_modules/next/dist/bin/next start -H 127.0.0.1 -p "${DASHBOARD_INTERNAL_PORT}" &
NEXT_PID=$!
caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
CADDY_PID=$!
echo "dashboard: Next.js on 127.0.0.1:${DASHBOARD_INTERNAL_PORT}, password gate on [::]:${PORT} as '${DASHBOARD_USERNAME}', proxying to ${LONGMEMORY_API_URL}"

shutdown() {
  kill -TERM "${NEXT_PID}" "${CADDY_PID}" 2>/dev/null || true
  wait "${NEXT_PID}" 2>/dev/null || true
  wait "${CADDY_PID}" 2>/dev/null || true
  exit 0
}
trap shutdown TERM INT

# Either process exiting takes the container down so Railway restarts it, instead of a gate that
# keeps answering 502 for a dead UI.
set +e
wait -n "${NEXT_PID}" "${CADDY_PID}"
status=$?
echo "dashboard: a supervised process exited (status ${status}); shutting down" >&2
kill "${NEXT_PID}" "${CADDY_PID}" 2>/dev/null || true
# Never exit 0 here: the restart policy is ON_FAILURE, which does not restart a clean exit.
if [ "${status}" -eq 0 ]; then status=1; fi
exit "${status}"
