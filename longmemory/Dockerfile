# LongMemory server: REST API plus MCP over HTTP.
#
# Upstream publishes no pullable image (the GHCR package is not public), so this builds from a
# pinned commit. Releases are not usable as pins: main is 155 commits past the v1.3.0 tag and
# package.json reports a LOWER version than that tag, so a commit SHA is the only coherent anchor.
ARG LM_COMMIT=4da4986d0069dbaa59d9209a84e2267749a67b3f
ARG NODE_IMAGE=node:22-bookworm-slim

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
# Fixes not yet upstream, one file each; every patch must apply or the build fails, so a bumped
# LM_COMMIT that already carries a fix breaks loudly instead of patching twice.
COPY patches/ /workspace/patches/
RUN git apply --verbose /workspace/patches/*.patch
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

# LONGMEMORY_HOST=:: gives Node a dual-stack socket, which Railway's IPv6-only private network
# needs; the image default of 0.0.0.0 is reachable from the public edge but not from the dashboard.
# The database lives in a SUBDIRECTORY of the mount: a Railway volume root holds a root-owned
# lost+found, and the server runs unprivileged.
ENV NODE_ENV=production \
    PORT=8080 \
    LONGMEMORY_HOST=:: \
    LONGMEMORY_DB_PATH=/data/db/longmemory.db \
    LONGMEMORY_MCP_HTTP=true \
    LONGMEMORY_TELEMETRY=false
EXPOSE 7331
COPY --chmod=755 entrypoint.sh /railway-entrypoint.sh
ENTRYPOINT ["/railway-entrypoint.sh"]
