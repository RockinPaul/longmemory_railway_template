# Changelog

## 2026-12-27: LongMemory 2.1.6, served through a Host gate

- LongMemory `9d1deee` (v2.0.1) → `4ff2e74`, the merge of release 2.1.6 into `main` on 2026-12-24
  (`package.json` 2.1.6; upstream published it to npm but did not tag it). It carries upstream's
  2.1.4 to 2.1.6 security work: every reported dependency advisory cleared (the MCP SDK's
  bearer-auth and HTTP transport ones among them), the dashboard proxy's path traversal closed in
  2.1.4 and again in 2.1.6, permission scoping unified across REST and MCP, and an outbound guard
  on connectors.
- **A plain pin bump does not work behind a domain, and deploys green anyway.** Since 2.1.5 the
  server answers `/v1/*` and `/mcp` only for a localhost `Host` header (its MCP endpoint only for
  `localhost:<port>`, with no setting to extend the list), and the dashboard's proxy route wants a
  caller bearer token that the dashboard's own pages never send. Measured on a copy with only the
  pin changed: healthchecks passed on both services, every API and MCP call through the public
  domain and from DSH over `longmemory.railway.internal` returned 403 `invalid_host`, and the
  dashboard signed in and answered 401 to its own requests.
- So the `longmemory` container now runs Caddy as the only listener on `PORT`, in front of the
  server on `127.0.0.1:7331`, and presents it with `Host: localhost:7331`. Nothing else is
  rewritten; the server checks the API key as before. Both processes run as the unprivileged user
  under a supervisor that exits non-zero if either dies.
- The dashboard's gate, after the password check, replaces the browser's `Authorization` header
  with the API key on `/api/longmemory/*`. Next.js runs without the key. The dashboard refuses to
  start if `LONGMEMORY_API_KEY` holds a character outside letters, digits and `. _ ~ + / = -`,
  because its proxy route would refuse that token on every request.
- No variable is added or removed, and the service ports, healthcheck paths and volume are
  unchanged, so an existing deployment and the DSH + LongMemory template pick this up as an
  ordinary redeploy.

### What changes for a running deployment

- The store migrates forward on first boot: schema migrations 4 to 8 (embedding cache, connector
  cursors, space quotas, placement history, quota counters) are added to the three v2.0.1 had.
  v2.0.1 has not been tried against a migrated database, so back up the volume first and treat a
  restore as the only way back.
- **`/v1/stats` and the dashboard's totals are now a scoped view, not the size of the store.** On
  the test copy they went from 5 nodes and 21 worlds to 3 and 3 right after the upgrade, with all
  5 nodes and 21 worlds still in the database and every memory still recalled; memories written
  into other projects before the upgrade were the ones no longer counted. A lower number after
  upgrading is not data loss. Recall project memories through MCP with their `project_id`.
- `longmemory_ingest` without a `project_id` now writes into the project named after the server's
  working directory (`app`), and `longmemory_recall` without one reads from it, so the two agree
  again for new memories. Memories stored without a project on v2.0.1 or earlier are not moved:
  `POST /v1/recall` and the dashboard return them, MCP recall without a `project_id` still does not.
- A request carrying an `Origin` header (a browser) is refused with 403 `invalid_origin` unless the
  origin is listed in `LONGMEMORY_ALLOWED_ORIGINS`. Requests without one are unaffected. On v2.0.1
  the header was ignored.
- One MCP tool is new (`longmemory_manage_memory`, 16 in all), and the MCP server now reports its
  version as 2.1.6.

### Rehearsal

All on Railway copies deployed from the template, with the synthetic embedding provider.

- **In place.** A copy on v2.0.1 was given two memories through REST, three through MCP (two in a
  project) and then switched to this branch on the same volume. Healthchecks ran and passed; the
  log showed no error; the database held migrations 1 to 8 and the same 5 nodes, 1 edge, 21 worlds
  and 7 entities. REST recall, MCP recall by project, and the dashboard's list, search and stats
  routes returned the old memories; new writes through REST, MCP and the dashboard were recalled.
  Without the key: REST 401, MCP 401. Dashboard without or with a wrong password: 401.
- **Fresh install.** A second copy was connected to this branch before its first boot (the v2.0.1
  deployment was removed with no runtime log). The database was created with migrations 1 to 8;
  the same checks passed; the first copy's key and password were refused (401). The server and the
  gate ran as uid 999. Killing the server process ended the container with status 137 and Railway
  restarted it with the data intact.
- **DSH + LongMemory.** A copy of that template wrote a project memory from inside the `dsh`
  container over the private network on v2.0.1, then its `longmemory` service was switched to this
  branch: the old memory was recalled, a new one written, and after a restart DSH's own MCP client
  connected (six authorised `/mcp` requests in the server log with no test traffic). The same copy
  on the pin-only commit answered 403 `invalid_host` to every one of those calls.
- `LONGMEMORY_ALLOWED_ORIGINS=https://app.example.org`: that origin 200 on REST and MCP with the
  right CORS preflight answer, another origin 403, no origin 200.
- Not exercised: semantic recall with a real embedding provider, and control mode
  (`LONGMEMORY_CONTROL_DB`, per-user tokens), which this template does not enable.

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
