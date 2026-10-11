# NOTICE — Penpot template

This is a community template. It is not affiliated with or endorsed by Kaleidos INC or Penpot. "Penpot" is a trademark of its owner.

## Upstream sources checked (2026-10-11)

| Source | Version / path | License | Use |
|---|---|---|---|
| penpot/penpot | `2.18.3`: `docker/images/docker-compose.yaml`, `Dockerfile.{frontend,backend,exporter,mcp}` | MPL-2.0 | Service topology, flags, ports, environment variables |
| penpot/penpot | `2.18.3`: `docker/images/files/nginx.conf.template`, `nginx-entrypoint.sh`, `nginx-resolvers.conf.template`, `nginx-{mcp,admin-console}-locations.conf.template` | MPL-2.0 | The frontend build patches the image's own template in place (string replacements in `patch-nginx.sh`); no file copied into this repository |
| penpot/penpot | `2.18.3`: `docs/technical-guide/getting-started/docker.md`, `docs/user-guide/account-teams/enterprise-plan.njk` | MPL-2.0 | 2.18 upgrade notes, Admin Console scope |
| penpot/penpot | `2.18.3`: `backend/src/app/{config,main}.clj`, `http/assets.clj`, `http/debug.clj`, `storage/s3.clj`, `rpc/commands/auth.clj`, `backend/scripts/run.template.sh`, `exporter/src/app/{config,http}.cljs`, `mcp/packages/server/src/PenpotMcpServer.ts` | MPL-2.0 | Config keys, S3 path-style behaviour, asset 307 flow, readiness endpoints, registration rules, JVM options, listener settings |
| rclone/rclone | `v1.75.2`, `rclone serve s3` docs | MIT | Gateway |
| Railway docs | Storage Buckets, Healthchecks | — | Bucket variables and URL style, healthcheck behaviour |

## Market templates and repos reviewed

| Code / repo | License | Use |
|---|---|---|
| `penpot` (base) | n/a (image-based) | Service map; nothing copied |
| `penpot-design` → github.com/gridalpha/penpot-railway (`_upstream/gridalpha__penpot-railway`) | none (all rights reserved) | Read only for the list of Railway-specific frontend issues; nothing copied. The frontend files here were written independently. |
| `penpot-figma-alternative` | n/a (image-based) | Reviewed only |

## Own prior work reused

`services/s3-gateway` is the same component as in this project's Mattermost template (`templates/42-mattermost`), written for these templates.

## Railway base services

`Postgres` copied from `templates/_railway-base/postgres.json` (unchanged).

## Runtime images

- `penpotapp/frontend:2.18.3`, `penpotapp/backend:2.18.3`, `penpotapp/exporter:2.18.3`, `penpotapp/mcp:2.18.3` — Penpot, MPL-2.0.
- `valkey/valkey:8.1.10` — BSD-3-Clause.
- `rclone/rclone:1.75.2` — MIT.
- `ghcr.io/railwayapp-templates/postgres-ssl:18` — PostgreSQL License.

All files in `template/` (Dockerfiles, scripts, nginx snippet, documentation) were written for this template.
