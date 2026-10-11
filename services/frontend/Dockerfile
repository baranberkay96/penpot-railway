# Penpot frontend (nginx + web app) for Railway.
#
# The official image needs three adjustments on Railway, applied at build time
# by patch-nginx.sh and at start by railway-entrypoint.sh:
#   1. `worker_processes auto` counts the host's CPU cores (dozens on Railway)
#      and each worker pre-allocates 65535 connections: hundreds of MB at idle.
#      Workers now follow the container's CPU quota (1-4) with 8192 connections.
#   2. Backend and exporter are proxied through nginx variables, so their
#      private hostnames are re-resolved (resolver valid=10s) instead of being
#      fixed at start. nginx neither fails when the backend is still deploying
#      nor keeps a stale address after the backend is redeployed.
#   3. A local /healthz, so Railway's healthcheck tests this container only
#      (/readyz is proxied to the backend).
#
# The Penpot version is this FROM line; keep backend, exporter and MCP on the
# same version.
FROM penpotapp/frontend:2.18.3

USER root

COPY --chmod=755 patch-nginx.sh /tmp/patch-nginx.sh
COPY --chmod=755 railway-entrypoint.sh /railway-entrypoint.sh
COPY healthz.conf /etc/nginx/overrides/server.d/00-railway-healthz.conf

RUN set -eux; \
    /tmp/patch-nginx.sh /tmp/nginx.conf.template; \
    rm /tmp/patch-nginx.sh; \
    bash -n /railway-entrypoint.sh; \
    chown penpot:penpot /tmp/nginx.conf.template /etc/nginx/overrides/server.d/00-railway-healthz.conf

USER penpot:penpot

ENV PORT=8080
EXPOSE 8080

ENTRYPOINT ["/bin/bash", "/railway-entrypoint.sh"]
CMD ["nginx", "-g", "daemon off;"]
