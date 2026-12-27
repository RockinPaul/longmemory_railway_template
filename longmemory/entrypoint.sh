#!/bin/bash
# Prepare the volume, pick an embedding provider, then start the server on loopback and the
# Host-rewriting gate in front of it, both unprivileged, and supervise them.
#
# Runs as root only long enough to fix ownership of the volume subdirectory: Railway mounts a
# volume whose root is owned by root and contains lost+found, and the server runs unprivileged.
set -euo pipefail

DB_DIR="$(dirname "${LONGMEMORY_DB_PATH:-/data/db/longmemory.db}")"

# The upstream default for this variable is EMPTY, which serves the API and MCP endpoint to anyone
# who finds the URL. A public Railway domain makes that unacceptable, so refuse to start.
if [ -z "${LONGMEMORY_API_KEY:-}" ]; then
  echo "LONGMEMORY_API_KEY is empty; refusing to start an unauthenticated memory store on a public URL" >&2
  exit 1
fi
if [ "${#LONGMEMORY_API_KEY}" -lt 16 ]; then
  echo "LONGMEMORY_API_KEY must be at least 16 characters" >&2
  exit 1
fi

mkdir -p "$DB_DIR"
chown -R longmemory:longmemory "$DB_DIR"

# Choose the embedding provider from whichever credential is present. Without one, LongMemory
# falls back to its "synthetic" provider, which is a bag of SHA-256 token hashes: texts that share
# words match, texts that share only meaning do not. That is lexical recall, not semantic, and it
# never raises an error - so say so loudly rather than let it look like a working feature.
if [ -z "${LONGMEMORY_EMBEDDING_PROVIDER:-}" ]; then
  if [ -n "${OPENAI_API_KEY:-}" ]; then
    LONGMEMORY_EMBEDDING_PROVIDER=openai
  elif [ -n "${GEMINI_API_KEY:-}" ]; then
    LONGMEMORY_EMBEDDING_PROVIDER=gemini
  elif [ -n "${LONGMEMORY_OLLAMA_URL:-}" ]; then
    LONGMEMORY_EMBEDDING_PROVIDER=ollama
  elif [ -n "${AWS_ACCESS_KEY_ID:-}" ]; then
    LONGMEMORY_EMBEDDING_PROVIDER=aws
  else
    LONGMEMORY_EMBEDDING_PROVIDER=synthetic
  fi
  export LONGMEMORY_EMBEDDING_PROVIDER
fi

if [ "$LONGMEMORY_EMBEDDING_PROVIDER" = "synthetic" ]; then
  echo "WARNING: no embedding credential found, using the built-in 'synthetic' provider." >&2
  echo "         Recall will match on shared WORDS, not on meaning. Set OPENAI_API_KEY or" >&2
  echo "         GEMINI_API_KEY on this service and redeploy for semantic recall." >&2
else
  echo "embedding provider: $LONGMEMORY_EMBEDDING_PROVIDER"
fi

GATE_PORT="${PORT:-8080}"
INTERNAL_PORT="${LONGMEMORY_INTERNAL_PORT:-7331}"
if [ "$GATE_PORT" = "$INTERNAL_PORT" ]; then
  echo "PORT and LONGMEMORY_INTERNAL_PORT are both ${GATE_PORT}; they must differ" >&2
  exit 1
fi

# The server binds loopback on its own port whatever LONGMEMORY_HOST or LONGMEMORY_PORT say: the
# gate is the only way in, and it tells the server the Host it accepts (see the Caddyfile).
gosu longmemory env LONGMEMORY_HOST=127.0.0.1 LONGMEMORY_PORT="$INTERNAL_PORT" \
  node /app/dist/cli/index.js serve --mcp-http "$@" &
SERVER_PID=$!

# Open the public port only once the server accepts connections, so the first request Railway
# routes here is never a 502 from a gate with nothing behind it.
for _ in $(seq 1 300); do
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    wait "$SERVER_PID" || status=$?
    echo "longmemory: the server exited during startup (status ${status:-0})" >&2
    exit "${status:-1}"
  fi
  if (exec 3<>"/dev/tcp/127.0.0.1/${INTERNAL_PORT}") 2>/dev/null; then break; fi
  sleep 0.2
done

# The gate gets a clean environment: it needs no API key and no provider credential.
gosu longmemory env -i PATH="$PATH" HOME=/tmp/caddy XDG_CONFIG_HOME=/tmp/caddy XDG_DATA_HOME=/tmp/caddy \
  PORT="$GATE_PORT" LONGMEMORY_INTERNAL_PORT="$INTERNAL_PORT" \
  caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
CADDY_PID=$!
echo "listening on [::]:${GATE_PORT} (gate) -> 127.0.0.1:${INTERNAL_PORT} (server), database in $DB_DIR"

shutdown() {
  kill -TERM "$SERVER_PID" "$CADDY_PID" 2>/dev/null || true
  wait "$SERVER_PID" 2>/dev/null || true
  wait "$CADDY_PID" 2>/dev/null || true
  exit 0
}
trap shutdown TERM INT

# Either process exiting takes the container down so Railway restarts it, instead of a gate that
# answers 502 for a dead server or a server nobody can reach.
set +e
wait -n "$SERVER_PID" "$CADDY_PID"
status=$?
echo "longmemory: a supervised process exited (status ${status}); shutting down" >&2
kill "$SERVER_PID" "$CADDY_PID" 2>/dev/null || true
# Never exit 0 here: the restart policy is ON_FAILURE, which does not restart a clean exit.
if [ "$status" -eq 0 ]; then status=1; fi
exit "$status"
