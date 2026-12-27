# LongMemory server: REST API plus MCP over HTTP, behind a Host-rewriting gate (see Caddyfile).
#
# Upstream publishes no pullable image (the GHCR package is not public), so this builds from a
# pinned commit. Upstream's tags are not a reliable anchor (2.1.6 has a changelog entry and an npm
# release but no tag, and the v2.0.1 tag has moved), so the anchor is a commit SHA, asserted after
# the fetch: the merge of release 2.1.6 into main on 2026-12-24, whose package.json says 2.1.6.
ARG LM_COMMIT=4ff2e74b46341e90a8b142e10d0cf065487650f0
ARG NODE_IMAGE=node:22-bookworm-slim
ARG CADDY_IMAGE=caddy:2.11.9-alpine

FROM ${CADDY_IMAGE} AS caddy

FROM ${NODE_IMAGE} AS build
ARG LM_COMMIT
RUN apt-get update \
    && apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /workspace
# Fetch exactly the pinned commit and prove it, so a moved branch cannot change the build.
RUN git init -q src \
    && git -C src remote add origin https://github.com/CaviraOSS/LongMemory.git \
    && git -C src fetch -q --depth 1 origin "${LM_COMMIT}" \
    && git -C src checkout -q FETCH_HEAD \
    && actual="$(git -C src rev-parse HEAD)" \
    && if [ "$actual" != "${LM_COMMIT}" ]; then \
         echo "expected ${LM_COMMIT}, got ${actual}" >&2; exit 1; \
       fi
WORKDIR /workspace/src
# Build the workspace, then reinstall only the server's production dependencies from the same
# frozen lockfile. Upstream's own Dockerfile instead packs a tarball and `npm install`s it without
# a lockfile, which re-resolves every dependency range on each build.
RUN corepack enable \
    && pnpm install --frozen-lockfile \
    && pnpm build \
    && rm -rf node_modules \
    && CI=true pnpm install --frozen-lockfile --prod --filter longmemory

FROM ${NODE_IMAGE} AS runtime
# gosu drops privileges after the entrypoint has fixed volume ownership as root.
RUN apt-get update \
    && apt-get install -y --no-install-recommends gosu ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --system longmemory \
    && useradd --system --gid longmemory --home /app longmemory
WORKDIR /app
COPY --from=build /workspace/src/package.json ./package.json
COPY --from=build /workspace/src/dist ./dist
COPY --from=build /workspace/src/docs ./docs
COPY --from=build /workspace/src/node_modules ./node_modules
# The gate: Caddy's static binary, the only listener on PORT. It listens dual-stack, which
# Railway's IPv6-only private network needs for the dashboard to reach this service.
COPY --from=caddy /usr/bin/caddy /usr/local/bin/caddy
COPY Caddyfile /etc/caddy/Caddyfile

# PORT is the gate's. The server itself listens on 127.0.0.1:LONGMEMORY_INTERNAL_PORT, which the
# entrypoint sets, so LONGMEMORY_HOST and LONGMEMORY_PORT are not configurable here.
# The database lives in a SUBDIRECTORY of the mount: a Railway volume root holds a root-owned
# lost+found, and the server runs unprivileged.
ENV NODE_ENV=production \
    PORT=8080 \
    LONGMEMORY_INTERNAL_PORT=7331 \
    LONGMEMORY_DB_PATH=/data/db/longmemory.db \
    LONGMEMORY_MCP_HTTP=true \
    LONGMEMORY_TELEMETRY=false
EXPOSE 8080
COPY --chmod=755 entrypoint.sh /railway-entrypoint.sh
ENTRYPOINT ["/railway-entrypoint.sh"]
