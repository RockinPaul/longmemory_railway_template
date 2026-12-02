# LongMemory dashboard: the Next.js web UI.
#
# It talks to the server through its own server-side proxy route (app/api/longmemory/[...path]),
# so the API key is read from LONGMEMORY_API_URL/LONGMEMORY_API_KEY in the Node process and never
# reaches the browser bundle. Upstream's NEXT_PUBLIC_* variables would expose it; they are not used.
ARG LM_COMMIT=9d1deee08df6f0e519aeb014390ab1429d11eebf
ARG NODE_IMAGE=node:20-alpine
ARG CADDY_IMAGE=caddy:2.11.9-alpine

FROM ${CADDY_IMAGE} AS caddy

FROM ${NODE_IMAGE} AS build
ARG LM_COMMIT
RUN apk add --no-cache git
WORKDIR /workspace
RUN git init -q src \
    && git -C src remote add origin https://github.com/CaviraOSS/LongMemory.git \
    && git -C src fetch -q --depth 1 origin "${LM_COMMIT}" \
    && git -C src checkout -q FETCH_HEAD \
    && actual="$(git -C src rev-parse HEAD)" \
    && if [ "$actual" != "${LM_COMMIT}" ]; then \
         echo "expected ${LM_COMMIT}, got ${actual}" >&2; exit 1; \
       fi
WORKDIR /workspace/src/dashboard
RUN npm ci && npm run build

FROM ${NODE_IMAGE} AS runtime
# The password gate: Caddy's static binary in front of Next.js, and bash for the entrypoint's
# two-process supervision (`wait -n`).
RUN apk add --no-cache bash
COPY --from=caddy /usr/bin/caddy /usr/local/bin/caddy
COPY Caddyfile /etc/caddy/Caddyfile
WORKDIR /app
COPY --from=build /workspace/src/dashboard/package.json ./package.json
COPY --from=build /workspace/src/dashboard/package-lock.json ./package-lock.json
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=build /workspace/src/dashboard/.next ./.next
COPY --from=build /workspace/src/dashboard/public ./public
COPY --from=build /workspace/src/dashboard/next.config.js ./next.config.js
RUN addgroup -g 1001 -S nodejs \
    && adduser -u 1001 -S nextjs -G nodejs \
    && chown -R nextjs:nodejs /app
USER nextjs
# PORT is Caddy's (the only public listener); Next.js listens on 127.0.0.1:3000 behind it. HOSTNAME
# is not set here: Railway injects it at run time, so the entrypoint passes -H to Next.js instead.
ENV NODE_ENV=production \
    PORT=8080
EXPOSE 8080
COPY --chmod=755 entrypoint.sh /railway-entrypoint.sh
ENTRYPOINT ["/railway-entrypoint.sh"]
