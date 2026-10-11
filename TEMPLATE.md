# Penpot 2 Design and Prototyping — composer spec

| Field | Value |
|---|---|
| Listing name | **Penpot 2 Design and Prototyping** (version label `2` = Penpot major, written without "v" like Penpot's own "Penpot 2.0"; image tags `2.18.3`) |
| Description | Open-source Figma alternative for design and prototyping, fully yours. (70 chars) |
| Category | Other |
| Tags | penpot, design, prototyping, figma-alternative, ui-design, collaboration |
| Base market templates | `penpot` (63 projects): official frontend/backend/exporter images, Valkey with upstream's memory policy, S3 asset storage, `PENPOT_PUBLIC_URI` from the Railway domain — kept as the service map. Rejected: `latest` tags, MinIO (`minio/minio:latest`, root user `admin`, console exposed publicly), a hardcoded `PENPOT_SECRET_KEY`, Valkey without password. `penpot-design` (gridalpha, 5 projects; its repo has **no licence**, read for ideas only, nothing copied): showed the Railway-specific frontend issues (nginx `worker_processes auto` on many-core hosts, upstream re-resolution, a local healthcheck, empty first-boot references) — re-implemented independently here; its direct Railway Bucket use relies on path-style requests, which new Railway Buckets do not accept. `penpot-figma-alternative` (5 projects): MinIO, `disable-secure-session-cookies` on HTTPS, no healthchecks — reviewed only. |
| Upstream checked | Penpot `2.18.3` (2026-10-06, latest): `docker/images/docker-compose.yaml`, `Dockerfile.{frontend,backend,exporter,mcp}`, `files/nginx.conf.template`, `files/nginx-entrypoint.sh`, `files/nginx-{mcp,admin-console}-locations.conf.template`, `files/nginx-resolvers.conf.template`, `docs/technical-guide/getting-started/docker.md` (2.18 upgrade notes), `docs/user-guide/account-teams/enterprise-plan.njk`, `backend/src/app/{config,main}.clj`, `backend/src/app/http/{assets,debug}.clj`, `backend/src/app/storage/s3.clj`, `backend/src/app/rpc/commands/auth.clj`, `backend/scripts/run.template.sh`, `exporter/src/app/{config,http}.cljs`, `mcp/packages/server/src/PenpotMcpServer.ts`. Pinned 2026-10-11. |

## Architecture

```
 browsers ──HTTPS/WSS──► Frontend (nginx :8080, web app; /api, /assets, /ws → Backend; /api/export → Exporter; /mcp/* → MCP)
                            │      ▲ 307 + presigned URL (x-host) for every asset, fetched server-side by nginx
                            ▼      │
                         Backend (JVM :6060, RPC API, websockets, workers) ── Postgres 18
                            │   └── Valkey 8.1 (notifications, rate limits, exporter queue)
                            ▼ path-style S3 (presign + put), private network
                         S3 Gateway (rclone serve s3 :9000) ──virtual-hosted S3──► Railway Bucket (penpot/…)
                         Exporter (headless Chromium :6061) ── renders from Frontend (private), Valkey
                         MCP (:4401/:4402) ── AI agents via /mcp/stream, /mcp/sse; Penpot plugin via /mcp/ws
```

**Storage path.** Penpot's S3 client (AWS SDK v2) switches to path-style addressing whenever an endpoint is configured (`s3.clj`: `pathStyleAccessEnabled` for both client and presigner). New Railway Buckets (Tigris) need virtual-hosted requests, so the backend talks to the `S3 Gateway` (`rclone serve s3`, same component as this project's Mattermost template), which stores every object in the Bucket. Assets are never fetched by browsers from the Bucket: the backend answers `/assets/by-id/…` with a 307 to a presigned gateway URL, and the frontend's nginx (`@handle_redirect`) fetches it over the private network and sets the content type from Penpot's metadata. No Bucket CORS, no public bucket, no service egress to the Bucket from browsers.

**Frontend image changes (`services/frontend`).**
1. `worker_processes auto` would start one nginx worker per host core (dozens on Railway), each with 65535 pre-allocated connections. Workers now follow the container's cgroup CPU quota (1–4, override `PENPOT_NGINX_WORKERS`), connections 8192.
2. The template's backend/exporter `proxy_pass` lines are static after `envsubst`, so nginx resolves the private hostnames once at start: it fails if the backend is not deployed yet and keeps a stale address after the backend redeploys. They now go through nginx variables, re-resolved with the image's own resolver (`valid=10s`). The patch script fails the build if the upstream template changes shape.
3. `/healthz` answers locally (the image's `/readyz` proxies to the backend).
4. Empty `${{Service.RAILWAY_PRIVATE_DOMAIN}}` references on a first boot fall back to `backend/exporter/mcp.railway.internal`.

## Services

| Service | Source | Start | Public | Healthcheck | Volume | Restart | Replicas |
|---|---|---|---|---|---|---|---|
| `Frontend` | repo `/services/frontend` (FROM `penpotapp/frontend:2.18.3`) | `railway-entrypoint.sh` → image entrypoint → nginx | domain → 8080 | `/healthz`, 300 s | — | ALWAYS | 1+ |
| `Backend` | image `penpotapp/backend:2.18.3` | image (`run.sh`; runs DB migrations on start) | — (private :6060) | `/readyz` (DB check), 600 s | — | ALWAYS | 1 |
| `Exporter` | image `penpotapp/exporter:2.18.3` | image | — (private :6061) | `/readyz`, 300 s | — | ALWAYS | 1+ |
| `MCP` | image `penpotapp/mcp:2.18.3` (multi-user mode) | image | — (private :4401/:4402) | — (no health route) | — | ALWAYS | 1 |
| `Valkey` | image `valkey/valkey:8.1.10` | `valkey-server --requirepass … --maxmemory 128mb --maxmemory-policy volatile-lfu` (upstream's limits) | — | — | — (ephemeral, as upstream) | ON_FAILURE ×10 | 1 |
| `S3 Gateway` | repo `/services/s3-gateway` (FROM `rclone/rclone:1.75.2`) | creates `penpot/` folder marker, then `rclone serve s3` | — (private :9000) | — | — | ALWAYS | 1 |
| `Postgres` | `ghcr.io/railwayapp-templates/postgres-ssl:18` (from `_railway-base/postgres.json`) | image | — | — | `/var/lib/postgresql/data` | ON_FAILURE ×10 | 1 |
| `Bucket` | Railway Bucket | — | — | — | — | — | — |

The backend applies its migrations on start (there is no separate migration command in the image); restart policy ALWAYS and a 600 s healthcheck cover a slow Postgres. The Admin Console (`penpotapp/admin-console`, new in 2.18) is not included: it only manages Penpot Enterprise organizations, upstream marks it optional in 2.18, and its image is not built from the public repository.

## Variables

**`Backend`** (owner of the shared values)

| Variable | Default | Notes |
|---|---|---|
| `PORT` | `6060` | Healthcheck port. |
| `PENPOT_FLAGS` | `enable-registration enable-login-with-password disable-email-verification enable-prepl-server enable-mcp` | Frontend and exporter reference it. See "Registration" below. |
| `PENPOT_PUBLIC_URI` | `https://${{Frontend.RAILWAY_PUBLIC_DOMAIN}}` | Change here for a custom domain. |
| `PENPOT_SECRET_KEY` | `${{secret(86)}}` | 512-bit-class key as upstream recommends; shared with the exporter. |
| `PENPOT_DATABASE_URI/USERNAME/PASSWORD` | `postgresql://${{Postgres.RAILWAY_PRIVATE_DOMAIN}}:5432/${{Postgres.PGDATABASE}}`, `${{Postgres.PGUSER}}`, `${{Postgres.PGPASSWORD}}` | |
| `PENPOT_REDIS_URI` | `redis://default:${{Valkey.VALKEY_PASSWORD}}@${{Valkey.RAILWAY_PRIVATE_DOMAIN}}:6379/0` | |
| `PENPOT_HTTP_SERVER_HOST`, `PENPOT_HTTP_SERVER_PORT` | `::`, `6060` | JVM listener, dual-stack. |
| `PENPOT_HTTP_SERVER_MAX_BODY_SIZE`, `…_MULTIPART_BODY_SIZE` | `367001600` | Upstream defaults (350 MiB). |
| `PENPOT_OBJECTS_STORAGE_BACKEND` | `s3` | |
| `PENPOT_OBJECTS_STORAGE_S3_ENDPOINT` | `http://${{S3 Gateway.RAILWAY_PRIVATE_DOMAIN}}:${{S3 Gateway.PORT}}` | |
| `PENPOT_OBJECTS_STORAGE_S3_BUCKET`, `…_REGION` | `penpot`, `us-east-1` | Logical bucket = folder in the Railway Bucket. |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | `${{S3 Gateway.GATEWAY_ACCESS_KEY}}`, `${{S3 Gateway.GATEWAY_SECRET_KEY}}` | Read by the AWS SDK's default credential chain. |
| `PENPOT_TELEMETRY_ENABLED` | `false` | Opt-in. |
| `JVM_OPTS` | `-Xms256m -Xmx2g` | Without a cap the JVM sizes its heap from the plan's memory limit. |
| `RAILWAY_DEPLOYMENT_DRAINING_SECONDS` | `30` | |

**`Frontend`**: `PORT=8080`; `PENPOT_FLAGS`, `PENPOT_PUBLIC_URI`, `PENPOT_HTTP_SERVER_MAX_BODY_SIZE` → `${{Backend.*}}`; `PENPOT_BACKEND_URI=http://${{Backend.RAILWAY_PRIVATE_DOMAIN}}:6060`; `PENPOT_EXPORTER_URI=http://${{Exporter.RAILWAY_PRIVATE_DOMAIN}}:6061`; `PENPOT_MCP_URI=http://${{MCP.RAILWAY_PRIVATE_DOMAIN}}:4401`; `PENPOT_MCP_URI_WS=http://${{MCP.RAILWAY_PRIVATE_DOMAIN}}:4402`.

**`Exporter`**: `PORT=6061`; `PENPOT_FLAGS`, `PENPOT_PUBLIC_URI`, `PENPOT_SECRET_KEY`, `PENPOT_REDIS_URI` → `${{Backend.*}}`; `PENPOT_INTERNAL_URI=http://${{Frontend.RAILWAY_PRIVATE_DOMAIN}}:8080`; `PENPOT_HTTP_SERVER_HOST=::`; `PENPOT_HTTP_SERVER_PORT=6061`.

**`MCP`**: `PENPOT_MCP_SERVER_HOST=::` (image default `0.0.0.0` is IPv4 only), `PENPOT_MCP_SERVER_PORT=4401`, `PENPOT_MCP_WEBSOCKET_PORT=4402`.

**`Valkey`**: `VALKEY_PASSWORD=${{secret(32)}}`, `VALKEY_URL`.

**`S3 Gateway`**: as in the Mattermost template, with `GATEWAY_BUCKETS=penpot`.

**Optional email (SMTP only, Railway Pro plan):** add `enable-smtp` to `PENPOT_FLAGS` and set `PENPOT_SMTP_HOST`, `PENPOT_SMTP_PORT`, `PENPOT_SMTP_USERNAME`, `PENPOT_SMTP_PASSWORD`, `PENPOT_SMTP_TLS=true`, `PENPOT_SMTP_DEFAULT_FROM`, `PENPOT_SMTP_DEFAULT_REPLY_TO` on `Backend`. Then replace `disable-email-verification` with `enable-email-verification` if you want verified sign-ups. Without SMTP, Penpot logs emails instead of sending them (team invitations are not delivered; invitees can still sign up with the invited address while registration is open).

## Registration and login

- Defaults follow upstream's compose: open registration with email + password, email verification off (no SMTP by default). The first person to sign up has no special rights; Penpot CE has no global admin role.
- To restrict sign-ups to your company, add `PENPOT_REGISTRATION_DOMAIN_WHITELIST=example.com,example.org` to `Backend`.
- To close registration after your team has joined, replace `enable-registration` with `disable-registration` in `Backend.PENPOT_FLAGS` and redeploy Backend and Frontend. Note: Penpot then also blocks sign-up through team invitations (`auth.clj`), so new members can only be created with the backend CLI: `python3 manage.py create-profile -e {email} -n {name} -p {password}` (via `railway ssh` into `Backend`; uses the localhost-only PREPL server enabled by `enable-prepl-server`).
- Secure session cookies stay on (the market templates' `disable-secure-session-cookies` is only for plain-HTTP setups).
- SSO (OIDC/Google/GitHub/GitLab/LDAP) can be added with Penpot's `PENPOT_OIDC_*` etc. variables and flags.

## Composer steps (Railway dashboard)

1. Add `Postgres` (`_railway-base/postgres.json`) and a Bucket named `Bucket`.
2. `Valkey`: image `valkey/valkey:8.1.10`, start command above, variables.
3. `S3 Gateway`: repo `baranberkay96/penpot-railway`, root `/services/s3-gateway`, variables.
4. `Backend`, `Exporter`, `MCP`: images `penpotapp/{backend,exporter,mcp}:2.18.3`, variables, healthchecks as in the table.
5. `Frontend`: repo `baranberkay96/penpot-railway`, root `/services/frontend`; domain → 8080; healthcheck `/healthz`.

## Improvements over market templates

| Area | Market templates | This template |
|---|---|---|
| Images | `latest` (`penpot`), 2.14.3 / 2.17.1 | All Penpot images pinned to `2.18.3` (current), same version everywhere |
| Object storage | MinIO (discontinued images, root credentials, public console) or a Railway Bucket addressed path-style | Railway Bucket through a private S3 gateway; assets served server-side by nginx, no CORS/public bucket |
| Secret key | Hardcoded in `penpot`; `secret(64)` elsewhere | `secret(86)` generated once, shared by reference with the exporter |
| Valkey | No password | Password, upstream memory policy |
| Frontend on Railway | Stock nginx: one worker per host core, upstream address fixed at start, `/readyz` tied to the backend | Workers from the CPU quota, runtime re-resolution of backend/exporter, local `/healthz`, first-boot fallbacks |
| Healthchecks | Missing in two of three | Frontend `/healthz`, Backend `/readyz` (DB), Exporter `/readyz` |
| IPv6 | Defaults (IPv4-only listeners) | Backend, exporter and MCP listen on `::` |
| Cookies | `disable-secure-session-cookies` on an HTTPS domain | Secure cookies |
| JVM | Heap sized from the plan limit | `-Xms256m -Xmx2g`, adjustable |
| MCP | Missing in two of three | Included (upstream 2.18 compose), proxied by the frontend |
| Docs | — | Registration options, SMTP on Pro, CLI user creation, Admin Console status |

## Resource profile and cost (Railway: RAM $10/GB-mo, vCPU $20/mo, volume $0.15/GB-mo, bucket $0.015/GB-mo)

| Service | Idle RAM | Typical RAM | Idle CPU | Typical CPU |
|---|---|---|---|---|
| Backend (JVM) | 0.8 GB | 1–2 GB | 0.02 | 0.1–0.6 |
| Exporter (Node + Chromium) | 0.35 GB | 0.4–1 GB (during exports) | 0 | 0–0.5 |
| MCP | 0.1 GB | 0.1–0.15 GB | 0 | 0–0.05 |
| Frontend (nginx) | 0.02 GB | 0.02–0.05 GB | 0 | 0.01–0.05 |
| S3 Gateway | 0.02 GB | 0.05–0.3 GB | 0 | 0.01–0.1 |
| Valkey | 0.02 GB | 0.02–0.13 GB | 0 | 0.01 |
| Postgres | 0.13 GB | 0.2–0.5 GB | 0.01 | 0.05–0.2 |
| **Total** | **~1.45 GB** | **~1.8–4 GB** | **~0.04 vCPU** | **~0.2–1.5 vCPU** |

Measured locally after start-up and a test upload: Backend 825 MiB (with a 1 GB heap cap), Exporter 352 MiB, MCP 95 MiB, Frontend 11 MiB, Gateway 19 MiB, Valkey 16 MiB, Postgres 130 MiB.

Estimated monthly cost: **idle ≈ $16** (1.45 GB × $10 + 0.04 vCPU × $20 + ~0.5 GB volume); **typical design team (5–20 designers) ≈ $25–55**; assets cost $0.015/GB in the Bucket. Minimum plan: **Hobby** (the backend alone exceeds Trial's comfortable range). Pro only for SMTP.

## Scaling

- Frontend and Exporter are stateless and can take more replicas (more concurrent exports: Exporter).
- Backend: scale vertically and raise `-Xmx` in `JVM_OPTS`; keep one replica unless you have verified Penpot's multi-instance setup (websocket notifications go through Valkey).
- Assets scale with the Bucket.

## Pinning and upgrades

Pinned 2026-10-11: `penpotapp/{frontend,backend,exporter,mcp}:2.18.3` (frontend tag in `services/frontend/Dockerfile`, the others in the service images), `valkey/valkey:8.1.10`, `rclone/rclone:1.75.2`, Postgres `postgres-ssl:18`. Upgrade all Penpot components together (they share the API contract and secret derivation); read the release notes and the "Upgrade" section of Penpot's Docker guide first (2.19+ will make the Admin Console mandatory). The backend migrates the database on start; back up Postgres first. `patch-nginx.sh` stops the frontend build if the nginx template changed.

## Verification checklist

- [ ] `S3 Gateway` logs `logical bucket 'penpot' ready`; the Bucket shows a `penpot/` folder.
- [ ] `Backend` logs migrations and becomes healthy (`/readyz` 200); `Exporter` healthy.
- [ ] `Frontend` logs `railway: nginx workers=N backend=http://backend.railway.internal:6060 …`; the domain opens Penpot's login page.
- [ ] Sign up, create a team and a file, import an image and a font → they render after a reload; objects appear under `penpot/` in the Bucket.
- [ ] Upload a profile picture → `/assets/by-id/{id}` returns the image (via 307 + nginx).
- [ ] Export a board to PNG and PDF (Exporter).
- [ ] Redeploy `Backend` only, keep the browser open → the app reconnects without a Frontend restart (runtime re-resolution).
- [ ] Optional: create an MCP key in Penpot and connect an MCP client to `https://{your-domain}/mcp/stream`.

## Local test (2026-10-11)

Built `services/frontend` and `services/s3-gateway`, ran the full stack (Postgres 18, Valkey 8.1.10, backend, exporter, MCP 2.18.3, a local S3 server standing in for the Bucket): backend migrations ran on PostgreSQL 18 and `/readyz` returned 200 after ~10 s; frontend `/healthz` and `/readyz` 200; exporter `/readyz` 200; `/mcp/stream` reached the MCP server. A profile created with `manage.py create-profile` logged in through the frontend, a profile photo upload was stored through the gateway as `penpot/aa/28/…` in the bucket, and `GET /assets/by-id/{id}` through the frontend returned 200 `image/jpeg` (backend 307 → nginx → presigned gateway URL, `ua=…:6060 : …:9000` in the access log). The nginx patch was verified in the built image (variables in every backend/exporter `proxy_pass`, workers placeholder replaced at start).

## Open questions

- Not deployed on Railway. The gateway's Bucket side (virtual-hosted, region `auto`) and the frontend's runtime DNS re-resolution against Railway's resolver need a first-deploy check; exports were not exercised end-to-end locally (exporter health only).
- `rclone serve s3` is labelled experimental by rclone; Penpot's operations (put, presigned get, delete) were tested. Server-side multipart copy is not implemented (Penpot does not use it).
- Penpot 2.19+ will require the Admin Console service; add `penpotapp/admin-console` (with `PENPOT_ADMIN_CONSOLE_URI` on frontend/backend and `enable-admin-console`) when upgrading.
- Open registration is the default (as upstream). Operators who want a closed instance should set a domain whitelist or `disable-registration` after onboarding; documented in the README.
- If Railway later accepts path-style requests on Buckets, the gateway can be dropped by pointing `PENPOT_OBJECTS_STORAGE_S3_ENDPOINT` at the Bucket (and the frontend's nginx would then fetch presigned Bucket URLs over the internet).
