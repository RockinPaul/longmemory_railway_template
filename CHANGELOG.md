# Changelog

## 2026-12-02: LongMemory v2.0.1

- LongMemory `4da4986` → `9d1deee`, the commit of release v2.0.1 (12 commits; its `package.json`
  says 2.1.0). The "v2" number is mostly a renumbering: the 1.0 rewrite this template already ran
  is what the v2.0.1 notes describe against v1.3.0.
- The `longmemory/patches/` step is gone: its one patch (embed project-scoped writes) is upstream
  as [CaviraOSS/LongMemory#217](https://github.com/CaviraOSS/LongMemory/pull/217) and no longer
  applies.
- What changes for a running deployment:
  - Memory **spaces**: every REST and MCP call takes an optional `space` (`personal`, `team:<id>`,
    or `all` for reads), and `GET /v1/whoami` reports the identity and its spaces. With the shared
    API key, as this template runs, there is one space, `personal`, backed by the same store as
    before.
  - `/health` reports only readiness; the store counts are behind the key at `/v1/stats`.
  - The server now reads `LONGMEMORY_TENANT_ID` and `LONGMEMORY_USER_ID` (default `default`). Older
    builds ignored them, so leave them unset on an existing deployment or its memories move out of
    reach.
  - MCP responses no longer carry embedding vectors or a duplicate `structuredContent`
    (`include_vectors: true` restores vectors per call).
  - The dashboard's server-side proxy only forwards `/v1/*` and `/health`.
  - New, opt-in: per-user bearer tokens and teams (`LONGMEMORY_CONTROL_DB`). Not enabled here.

### Upgrading an existing deployment

Back up the volume first. The store schema is unchanged, and an upgrade in place keeps every
memory: tested on a copy holding memories written through REST and MCP before the upgrade, which
kept its counts, returned the ones stored without a project from `POST /v1/recall` and the
project-scoped ones from `longmemory_recall` with that `project_id`, exactly as before.

**One behaviour change can make memories look lost to an MCP client.** On v2.0.1,
`longmemory_recall` *without* a `project_id` answers `project_missing: true` with no items, because
it now resolves the missing id to a project named after the server's working directory (`app`),
which does not exist. On the previous pin the same call searched every memory stored without a
project. Memories stored without a project (by `POST /v1/ingest`, or by `longmemory_ingest` with
no `project_id`, before or after the upgrade) are therefore unreachable through MCP recall, though
`POST /v1/recall`, the dashboard and `longmemory_explain` by id still return them. Clients that
always pass a `project_id` are unaffected. Upstream changed this area again after v2.0.1.

## 2026-12-02: dashboard password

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
