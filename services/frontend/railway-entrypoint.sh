#!/bin/bash
# Start wrapper for the Penpot frontend on Railway: sizes nginx workers to the
# container's CPU quota, fills in upstream defaults, then runs the image's own
# entrypoint (which renders config.js and nginx.conf from PENPOT_* variables).
set -euo pipefail

log() { echo "railway: $*"; }

# Workers = CPU quota from cgroup v2 (rounded up), clamped to 1..4.
workers="${PENPOT_NGINX_WORKERS:-}"
if [ -z "${workers}" ]; then
    workers=2
    if [ -r /sys/fs/cgroup/cpu.max ]; then
        read -r quota period _ < /sys/fs/cgroup/cpu.max || true
        if [ "${quota:-max}" != "max" ] && [ "${period:-0}" -gt 0 ] 2>/dev/null; then
            workers=$(( (quota + period - 1) / period ))
        fi
    fi
    [ "${workers}" -lt 1 ] && workers=1
    [ "${workers}" -gt 4 ] && workers=4
fi
sed -i "s/__RAILWAY_NGINX_WORKERS__/${workers}/" /tmp/nginx.conf.template

# A reference such as ${{Backend.RAILWAY_PRIVATE_DOMAIN}} can render empty while
# that service has no deployment yet; fall back to the template's service names.
default_uri() {
    local name="$1" fallback="$2" current="${!1:-}"
    case "${current}" in
        "" | "http://:"* | "https://:"*)
            export "${name}=${fallback}"
            log "${name} empty, using ${fallback}"
            ;;
    esac
}
default_uri PENPOT_BACKEND_URI  "http://backend.railway.internal:6060"
default_uri PENPOT_EXPORTER_URI "http://exporter.railway.internal:6061"
if [[ "${PENPOT_FLAGS:-}" == *"enable-mcp"* ]]; then
    default_uri PENPOT_MCP_URI    "http://mcp.railway.internal:4401"
    default_uri PENPOT_MCP_URI_WS "http://mcp.railway.internal:4402"
fi
case "${PENPOT_PUBLIC_URI:-}" in
    "" | "https://" | "http://")
        if [ -n "${RAILWAY_PUBLIC_DOMAIN:-}" ]; then
            export PENPOT_PUBLIC_URI="https://${RAILWAY_PUBLIC_DOMAIN}"
        fi
        ;;
esac

log "nginx workers=${workers} backend=${PENPOT_BACKEND_URI} exporter=${PENPOT_EXPORTER_URI} public=${PENPOT_PUBLIC_URI:-unset}"
exec /bin/bash /entrypoint.sh "$@"
