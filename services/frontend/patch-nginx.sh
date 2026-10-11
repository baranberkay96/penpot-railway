#!/bin/bash
# Build-time patch of Penpot's nginx.conf.template (see Dockerfile). Fails the
# build if the upstream template changed shape, so an image upgrade can never
# silently ship without the Railway fixes.
set -euo pipefail
tpl="$1"

replace() {
    local from="$1" to="$2"
    grep -qF -- "${from}" "${tpl}" || { echo "patch-nginx: '${from}' not found in ${tpl}" >&2; exit 1; }
    FROM="${from}" TO="${to}" perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "${tpl}"
}

# 1. Worker count is filled in at container start; connection pool sized down.
replace 'worker_processes auto;' 'worker_processes __RAILWAY_NGINX_WORKERS__;'
replace 'worker_connections 65535;' 'worker_connections 8192;'

# 2. Upstreams through variables (re-resolved at runtime). Without a URI part,
#    proxy_pass forwards the original request path, which equals the old
#    explicit paths for these locations (/assets, /api, /ws/notifications).
replace 'client_max_body_size $PENPOT_HTTP_SERVER_MAX_BODY_SIZE;' '# Railway: upstreams resolved per request (see Dockerfile).
        set $railway_backend "$PENPOT_BACKEND_URI";
        set $railway_exporter "$PENPOT_EXPORTER_URI";

        client_max_body_size $PENPOT_HTTP_SERVER_MAX_BODY_SIZE;'
replace 'proxy_pass $PENPOT_BACKEND_URI/assets;' 'proxy_pass $railway_backend;'
replace 'proxy_pass $PENPOT_EXPORTER_URI;' 'proxy_pass $railway_exporter;'
replace 'proxy_pass $PENPOT_BACKEND_URI/api;' 'proxy_pass $railway_backend;'
replace 'proxy_pass $PENPOT_BACKEND_URI$request_uri;' 'proxy_pass $railway_backend$request_uri;'
replace 'proxy_pass $PENPOT_BACKEND_URI/ws/notifications;' 'proxy_pass $railway_backend;'

if grep -n 'proxy_pass \$PENPOT_' "${tpl}"; then
    echo "patch-nginx: unpatched static upstream left in ${tpl}" >&2
    exit 1
fi
echo "patch-nginx: ${tpl} patched"
