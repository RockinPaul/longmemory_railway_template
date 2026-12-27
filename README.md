# LongMemory on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/longmemory?referralCode=YqmMB-&utm_medium=integration&utm_source=template&utm_campaign=generic)

Self-host [LongMemory](https://github.com/CaviraOSS/LongMemory), a persistent memory store for LLM
applications. It gives your assistants a place to remember things across sessions, over a REST API
and an MCP endpoint that Claude Desktop, GitHub Copilot, Codex and other MCP clients connect to
directly.

This template deploys the server and its web dashboard, with the memory database on a volume.

## What gets deployed

| Service | Build | Public | Purpose |
|---|---|---|---|
| `longmemory` | upstream source, pinned commit | yes | REST API (`/v1/*`), MCP endpoint (`/mcp`), SQLite database on a volume |
| `dashboard` | upstream `dashboard/`, pinned commit, behind a password | yes | Next.js UI to browse, search and manage memories |

There is no external database. LongMemory stores everything in SQLite on the `longmemory` service's
volume, which keeps this a cheap two-service deployment.

## First run

1. Deploy the template. Both services build from source, so the first deploy takes several minutes.
2. Open the `dashboard` service's URL and sign in as `admin` with the `DASHBOARD_PASSWORD` from the
   `dashboard` service's variables.
3. To connect an MCP client, point it at `https://YOUR-LONGMEMORY-DOMAIN/mcp` and send the
   `LONGMEMORY_API_KEY` as a bearer token. Copy that key from the `longmemory` service's variables.

## Set an embedding key, or recall will be poor

This is the one thing worth doing before you rely on it.

LongMemory supports OpenAI, Gemini, AWS Bedrock and Ollama embeddings, and **none is required**.
Without one it falls back to a built-in `synthetic` provider, which builds vectors by summing
SHA-256 hashes of the words in a text. It never errors, so it looks like it is working, but:

- Queries that share actual words with a memory do retrieve it (a query repeating three words of a
  stored sentence scored 0.656 in testing).
- Queries that share only *meaning* do not. Everything unrelated clusters around 0.265, which is
  noise rather than ranking.
- In `strict` recall mode the confidence floor then filters those weak matches out, so a query can
  fail to return the very memory it was describing. `associative` mode still returns it.

Set `OPENAI_API_KEY` or `GEMINI_API_KEY` on the `longmemory` service and redeploy. The entrypoint
picks the provider automatically from whichever key it finds, and logs a warning on every boot
while it is running on `synthetic`.

## Variables

Everything is wired for you; these are the ones worth knowing.

| Service | Variable | Default | Purpose |
|---|---|---|---|
| `longmemory` | `LONGMEMORY_API_KEY` | generated (48 chars) | Bearer token for the API and MCP endpoint. The container refuses to start if it is empty or under 16 characters. |
| `longmemory` | `OPENAI_API_KEY` | empty | Enables real semantic embeddings. See above. |
| `longmemory` | `GEMINI_API_KEY` | empty | Alternative embedding provider. |
| `longmemory` | `LONGMEMORY_TELEMETRY` | `false` | Upstream defaults this to `true`; this template turns it off. |
| `longmemory` | `LONGMEMORY_ALLOWED_ORIGINS` | empty | Only for browser clients: comma-separated origins (for example `https://app.example.org`) allowed to call the API. A request that carries any other `Origin` header gets 403 `invalid_origin`; requests without one, which is every MCP client and server-side caller, are unaffected. |
| `dashboard` | `LONGMEMORY_API_URL` | private URL | Set by reference; the dashboard reaches the server over the private network. |
| `dashboard` | `LONGMEMORY_API_KEY` | reference | Must match the server's key; set by reference. |
| `dashboard` | `DASHBOARD_PASSWORD` | generated (24 chars) | Password for the dashboard (user `admin`). The container refuses to start if it is empty or under 12 characters. |
| `dashboard` | `DASHBOARD_USERNAME` | `admin` | Optional; set it to change the sign-in name. |

## Security notes

- **The API key and the dashboard password are the boundaries.** Anyone holding the key can read and
  write every memory through the API. The dashboard calls the API with that key for whoever is signed
  in, so its password is worth exactly as much. Before 2026-12-02 the dashboard had no password at
  all: anyone who found its URL could read and write memories through it.
- **`user_id` is metadata, not tenancy.** A recall sent with one `user_id` returns memories ingested
  under a different one; they all live in one store. Do not treat `user_id` as separation between
  customers or colleagues. Upstream's `worlds` concept is the thing to look at if you need that.
- **`/health` is intentionally unauthenticated** so the platform can probe it. It reports readiness
  only (`"ok": true`); the store counts moved behind the key to `/v1/stats`.
- The key never reaches the browser. Next.js listens on `127.0.0.1:3000` only; Caddy, in the same
  container, is the only listener on `PORT` and asks for the password (HTTP basic auth, hashed at
  start from stdin, so the password is never in a process's arguments). Once the password is
  accepted, Caddy replaces the browser's `Authorization` header with `Bearer LONGMEMORY_API_KEY` on
  `/api/longmemory/*` only; the dashboard's proxy route forwards that header to the server. Next.js
  itself runs without the key. Upstream also offers `NEXT_PUBLIC_API_KEY` for direct browser calls;
  this template does not use it, because any `NEXT_PUBLIC_*` value ships to the client.
- **Keep `LONGMEMORY_API_KEY` to letters, digits and `. _ ~ + / = -`.** The dashboard's proxy route
  refuses any other bearer token, so the dashboard container refuses to start with one. The
  generated key always fits.

## How it fits together

- The browser talks to `dashboard`; `dashboard` talks to `longmemory` over Railway's private
  network; MCP clients talk to `longmemory` directly over HTTPS.
- **The server sits behind a Host-rewriting gate.** Since LongMemory 2.1.5 the server answers
  `/v1/*` and `/mcp` only when the request's `Host` header names localhost, and its MCP endpoint
  accepts exactly `localhost:<its port>`; upstream has no setting for that list. Behind any domain
  (the public one, or `longmemory.railway.internal` from the dashboard) every call gets
  403 `invalid_host` while `/health` stays green. So Caddy, in the `longmemory` container, is the
  only listener on `PORT` (dual-stack, which Railway's IPv6 private network needs), and proxies to
  the server on `127.0.0.1:7331` with `Host: localhost:7331`. Nothing else is rewritten: the server
  still checks the API key on every request, and `/health` is proxied, so a dead server fails the
  healthcheck. `LONGMEMORY_HOST` and `LONGMEMORY_PORT` are set by the entrypoint and are not
  configurable; `LONGMEMORY_INTERNAL_PORT` moves the inner port if 7331 ever collides.
- Both processes run as the unprivileged `longmemory` user under a small supervisor. If either
  exits, the container exits non-zero and Railway restarts it.
- Upstream's optional rate limit (`LONGMEMORY_RATE_LIMIT_ENABLED`) counts by connecting address,
  which behind the gate is always `127.0.0.1`: if you turn it on, all callers share one bucket.
- The dashboard's entrypoint starts Next.js with `-H 127.0.0.1 -p 3000`, which overrides the
  `HOSTNAME` Railway injects at run time, and runs Caddy beside it. If either process exits, the
  container exits non-zero and Railway restarts it.
- The database lives in `/data/db`, a subdirectory of the volume, because a Railway volume root
  contains a root-owned `lost+found`. The entrypoint creates and chowns it as root, then drops to
  an unprivileged user with `gosu`.
- Healthchecks are `/health` on the server and `/api/settings` on the dashboard. On the dashboard,
  Caddy lets only Railway's probe (which arrives with `Host: healthcheck.railway.app`) reach that path
  without the password, proxies it to Next.js so a dead UI fails the check, and answers it with a
  bare `ok`. Everything else, `/api/settings` included, needs the password.

## Bumping LongMemory

Both Dockerfiles pin a commit SHA and assert it after fetching, so a moved branch fails the build
instead of silently changing it. Upstream's tags are not an anchor: 2.1.6 has a changelog entry and
an npm release but no tag, the `v2.0.1` tag has moved since it was pinned here, and the `v2.0.1`
tree's `package.json` said 2.1.0. Pin a commit on `main` whose `package.json` and `CHANGELOG.md`
agree on the release. The current pin is `4ff2e74`, the merge of release 2.1.6 (2026-12-24).

Change `LM_COMMIT` in `longmemory/Dockerfile` and `dashboard/Dockerfile` to the same new SHA. The
server's runtime dependencies come from upstream's frozen `pnpm-lock.yaml` at that commit.

**A green deploy does not prove a bump.** `/health` is exempt from the server's Host and key checks,
so the 2.1.6 pin without the gate deployed green and answered 403 to every API and MCP call, and
the dashboard signed in and showed nothing. After any bump, call `/v1/whoami` and `/mcp` through
the public domain with the key, and open a dashboard page that lists memories. The DSH + LongMemory
template builds its `longmemory` service from this repository's `longmemory/` directory, so also
check a copy of that template: its agent reaches this server at `longmemory.railway.internal`.

## Component licenses

The wrapper files here are MIT (see `LICENSE`). LongMemory itself is Apache-2.0.
