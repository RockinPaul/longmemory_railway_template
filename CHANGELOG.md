# Changelog

## 2026-12-02

- The dashboard is now behind a password. It forwards `/api/longmemory/*` to the server with the
  server's API key and Next.js has no login of its own, so until now anyone who found the dashboard
  URL could read and write every memory, and reach `/mcp`, without the key. Caddy now runs in the
  dashboard container as the only listener and asks for `admin` / `DASHBOARD_PASSWORD`, which the
  template generates (`${{secret(24)}}`). Next.js listens on loopback only.
- The healthcheck path is unchanged (`/api/settings`). Caddy lets Railway's probe through to it
  without the password and answers it with a bare `ok`; every other request to it needs the password.

### Upgrading an existing deployment

Before redeploying, add a `DASHBOARD_PASSWORD` variable of at least 12 characters to the `dashboard`
service (Railway's "Generate" button, or any long random string). Without it the new dashboard
refuses to start, the deployment fails its healthcheck, and Railway keeps the old, unprotected one
running. Nothing changes on the `longmemory` service or for MCP clients.

## 2026-11-18

- Server runtime dependencies now come from upstream's frozen `pnpm-lock.yaml`. The build used to
  pack a tarball and `npm install` it without a lockfile, so every build (and every one-click copy)
  re-resolved dependency ranges.
- `railway.json` removed from both services. Config-as-code is deprecated and new services (every
  one-click copy) never read it; the template definition carries the healthchecks and restart
  policy.

## 2026-09-30

- Server build applies `longmemory/patches/` on top of the pinned commit.
- First patch: project-scoped writes (`longmemory_ingest` with `project_id`,
  `longmemory_remember_decision`, connector imports) are now embedded. Upstream stored them with no
  semantic vector, so they never received a vector score in recall
  ([CaviraOSS/LongMemory#216](https://github.com/CaviraOSS/LongMemory/issues/216), fix in
  [#217](https://github.com/CaviraOSS/LongMemory/pull/217)).

## 2026-09-12

Initial template.

- Two services: `longmemory` (server, volume) and `dashboard` (Next.js UI).
- Both pinned to upstream commit `188a1dec829c69a97e6de6fe359ea0dd98080c10`, asserted at build time
  because upstream's release tags are behind its default branch and report a lower version.
- Server refuses to start without a `LONGMEMORY_API_KEY` of at least 16 characters; upstream
  defaults it to empty, which serves the API to anyone.
- `LONGMEMORY_HOST=::` for the IPv6 private network; `HOSTNAME=::` exported in the dashboard
  entrypoint because Railway injects `HOSTNAME` at run time and Next.js binds it.
- Database in `/data/db`, created and chowned as root before dropping privileges with `gosu`.
- Embedding provider selected automatically from whichever credential is present, with a startup
  warning when falling back to the built-in `synthetic` provider.
- Telemetry off by default (upstream enables it).
