# Mosaic Server — Implementation Plan

Implementation brief for `server/`. The authoritative behaviour lives in
[`sync-service.md`](sync-service.md); this document is the order of work, file ownership,
acceptance gates and machinery a subagent needs to build it without guessing.

Read first: [`sync-service.md`](sync-service.md) (spec), [`data-contract.md`](data-contract.md)
(payload/merge), [`architecture.md`](architecture.md) (topology, ADRs), [`publishing.md`](publishing.md)
(no infrastructure details in the repo).

Status: ready to build. Nothing in the app depends on it before milestone **M2**.

---

## 1. Scope

**In scope:** anonymous accounts, encrypted item sync with `baseRev` CAS, blind-mailbox pairing,
key rotation, quotas, 12-month retention GC, observability, deployment, backups, runbooks.

**Out of scope:** reading payloads, accounts with credentials, device lists, sharing between
people, push notifications, real-time sockets, multi-region, admin HTTP surface, analytics.

---

## 2. Decisions (locked)

| Area | Decision |
|---|---|
| Runtime | **Node 22 LTS** (x86-64-v2 or arm64 host) |
| Framework | **Fastify 5** |
| Validation / contract | **Zod 4** → `shared/openapi.yaml` generated and committed |
| DB | **Postgres 17**, plain SQL via `pg` — **no ORM** |
| Migrations | `node-pg-migrate`, forward-only, numbered SQL |
| Auth | `Authorization: Bearer <K>`; store `SHA-256(K)` only; constant-time compare |
| Crypto | server never decrypts; validates `enc`, nonce length, ciphertext size |
| Rate limits | `@fastify/rate-limit`, single-node in-memory store |
| Logging | `pino` (JSON), request id, no secrets, no payloads |
| Metrics | `prom-client` on `/metrics`, bound to localhost |
| Tests | `vitest` + real Postgres (compose service), `fastify.inject()` |
| Lint/format | **Biome** + `tsc --noEmit` |
| Packaging | pnpm, multi-stage Dockerfile, distroless Node base, non-root |
| TLS | terminated at the edge tunnel; Caddy is a plain reverse proxy |
| Hosting policy | decided at SER8–SER9 (public vs invite-only); nothing depends on it |

---

## 3. Layout

```
server/
├── package.json  pnpm-lock.yaml  tsconfig.json  biome.json  vitest.config.ts
├── .env.example                       # committed, placeholders only
├── Dockerfile  compose.yaml  compose.prod.yaml
├── src/
│   ├── main.ts                        # bootstrap: config → pool → server → listen
│   ├── app.ts                         # buildApp(): Fastify instance, injectable for tests
│   ├── config.ts                      # zod-parsed env, fails fast with a readable message
│   ├── errors.ts                      # ApiError → { error: { code, message } }
│   ├── auth.ts                        # bearer → key_hash → account; constant-time
│   ├── quota.ts                       # item/byte/request limits
│   ├── crypto.ts                      # sha256 hex, size/shape validation (no decryption)
│   ├── routes/
│   │   ├── health.ts                  # GET /healthz, /readyz
│   │   ├── account.ts                 # POST/GET/DELETE /v1/account, PUT /v1/account/key
│   │   ├── state.ts                   # GET/PUT /v1/state
│   │   └── pair.ts                    # POST /v1/pair/mailbox, GET /v1/pair/mailbox/:pairId
│   ├── db/
│   │   ├── pool.ts                    # pg.Pool, graceful shutdown
│   │   ├── accounts.ts                # create/find/delete/rotate
│   │   ├── items.ts                   # state read/apply (CAS transaction)
│   │   ├── pairing.ts                 # deposit/claim (atomic)
│   │   └── gc.ts                      # expired mailboxes, idle accounts
│   ├── telemetry/{logger.ts,metrics.ts}
│   ├── admin.ts                       # CLI: delete <account-id> | gc
│   └── migrate.ts                     # apply migrations (compose one-shot)
├── migrations/                        # 001_initial.sql, 002_…, forward-only
├── test/
│   ├── helpers/{db.ts,app.ts,factory.ts}
│   ├── health.test.ts  account.test.ts  state.test.ts  rotation.test.ts
│   ├── pairing.test.ts  quota.test.ts  gc.test.ts  contract.test.ts
│   └── fixtures/                      # small sealed blobs, no real user data
└── deploy/
    ├── Caddyfile  compose.prod.yaml  backup.sh
    ├── k6/sync.js
    ├── grafana/dashboard.json  prometheus/alerts.yml
    └── runbooks/{deploy,rollback,restore,key-rotation,disk-full,abuse}.md
```

`server/**` is the only tree this plan touches. `shared/openapi.yaml` is written by the
generator and owned by the orchestrator.

---

## 4. Toolchain and commands

```bash
pnpm install
pnpm dev                 # tsx watch src/main.ts
pnpm build               # tsc -p tsconfig.build.json → dist/
pnpm start               # node dist/main.js
pnpm migrate             # node-pg-migrate up
pnpm test                # vitest run (needs Postgres)
pnpm test:watch
pnpm typecheck           # tsc --noEmit
pnpm lint                # biome check .
pnpm openapi:generate    # Zod → ../shared/openapi.yaml
pnpm openapi:check       # regenerate + git diff --exit-code
pnpm admin -- gc         # operator CLI (compiled form: node dist/admin.js gc)
```

`tsconfig.json`: `strict`, `noUncheckedIndexedAccess`, `module: nodenext`, `target: es2023`,
`verbatimModuleSyntax`. No `any` outside `test/fixtures`.

### 4.1 Dev host (private, via an SSH tunnel)

The service is developed against a **private dev host** (a small Linux box on the home network),
not against Docker on a laptop. Production is a separate, economical VPS chosen at SER8–SER9; the dev box
is never exposed to the internet.

```
laptop ── ssh -L 5432,8080 ──► dev host
                               postgres  (bound to 127.0.0.1 only)
                               api       (compose, 127.0.0.1:8080)
                               volume    mosaic_dev
```

- **Access is the tunnel only.** Postgres listens on `127.0.0.1`; no port is opened on any
  interface, no `pg_hba` entry for the LAN. SSH key auth, password auth disabled.
- **Databases are separated by environment**: `mosaic_dev` (dev data, may be wiped),
  `mosaic_test_<runid>` (created and dropped by the test helper), `mosaic` (production, on the
  VPS). Different volumes, different secrets, no shared dumps.
- **Deploy loop**: edit and test on the laptop, `git push`, then on the dev host
  `git pull && docker compose up -d --build`. Compose runs the `migrate` job first; `/readyz`
  gates the restart. This is the production runbook, rehearsed every commit.
- **Laptops need Node 22 + pnpm** to typecheck and test; Docker is optional and only needed for a
  local fallback. Integration tests point at the tunnel:
  `MOSAIC_DATABASE_URL=postgres://mosaic@127.0.0.1:5432/mosaic_test_…`.
- **Client testing uses the same tunnel**: the iOS simulator reaches `127.0.0.1:8080` and the
  Android emulator reaches `10.0.2.2:8080`, both on the laptop. Dev traffic is plain HTTP on
  loopback; production is HTTPS only.
- **No production data on the dev host, ever.** Restoring a prod dump onto dev for debugging is a
  privacy incident.

---

## 5. Configuration

All via environment, parsed by `config.ts` with Zod; missing/invalid → exit with a message naming
the variable (never a stack trace with values).

| Variable | Default | Notes |
|---|---|---|
| `MOSAIC_ADDR` | `0.0.0.0:8080` | bind inside the container |
| `MOSAIC_DATABASE_URL` | — | required |
| `MOSAIC_MAX_ITEMS` | `5000` | per account |
| `MOSAIC_MAX_BYTES` | `5242880` | per account |
| `MOSAIC_MAX_BODY` | `2097152` | default route body cap |
| `MOSAIC_ROTATE_MAX_BODY` | `6291456` | rotation only |
| `MOSAIC_RATE_KEY` | `60` | requests/min |
| `MOSAIC_RATE_IP` | `600` | requests/min |
| `MOSAIC_PAIR_TTL` | `120` | seconds |
| `MOSAIC_GC_DAYS` | `365` | idle accounts |
| `MOSAIC_TRUST_PROXY` | `true` | required behind the tunnel for per-IP limits |
| `MOSAIC_LOG_LEVEL` | `info` | `debug` never logs bodies |

`.env.example` commits placeholders only. `.env` is gitignored (`server/.env` is already in the
root `.gitignore`).

---

## 6. Contract workflow

1. Zod schemas live next to the routes (`routes/*.schemas.ts`) and are the single source.
2. `pnpm openapi:generate` writes `shared/openapi.yaml` (OpenAPI 3.1) with servers, tags, examples
   and the error envelope.
3. CI runs `pnpm openapi:check`; a schema change without regenerating fails the build.
4. The iOS/Android clients are hand-written but tested against `shared/fixtures/merge/*` and the
   OpenAPI examples. No client code generation — the contract is small and explicit.
5. Any breaking change is a `/v2`; additive fields are fine.

---

## 7. Task breakdown

Each task ends with: `pnpm typecheck && pnpm lint && pnpm test` green, and the acceptance command
in the task. Tasks are ordered; SER1–SER3 can run while the iOS app is being scaffolded.

Milestone mapping from `sync-service.md` §11: **SER1–SER3**, **SER4–SER7**, **SER8–SER9**.

### SER1 — Scaffold, Postgres, health (½ day)

**Deliver:** `package.json`, tsconfig, Biome, Vitest, `compose.yaml` (`db` + `api`), migration
`001_initial.sql` (the three tables and indexes from `sync-service.md` §6), `config.ts`,
`db/pool.ts`, `app.ts`, `main.ts`, `routes/health.ts`, `migrate.ts`, test helper that creates a
throwaway database per suite.

**Tests:** `/healthz` 200 without DB; `/readyz` 200 with DB, 503 when the pool is closed; graceful
shutdown closes the pool.

**Accept:** on the dev host, `docker compose up -d` with the `migrate` job runs green; from the
laptop through the tunnel, `pnpm test` passes and `curl 127.0.0.1:8080/readyz` → `{"ok":true}`.
Local Docker is optional and may be skipped.

### SER2 — Accounts (½ day)

**Deliver:** `POST /v1/account` (idempotent: same key → `200` with the existing account),
`GET /v1/account` (`id, items, bytes, createdAt, lastSeenAt`), `DELETE /v1/account` (cascade,
`204`), auth middleware, `errors.ts`.

**Tests:** create → `201` with UUID; repeat → `200`, same id; delete → cascade, then any call
`401`; malformed key (`< 32 bytes`) → `400`.

**Accept:** the three calls work via curl; `select count(*) from item` is 0 after delete.

### SER3 — State and CAS (1 day)

**Deliver:** `GET /v1/state?since=` → `{ rev, items }` (ordered by `rev`), `PUT /v1/state` with
`baseRev`, `409` payload, per-row upsert, `rev` allocation via `SELECT … FOR UPDATE`, validation
(`enc == "gcm1"`, nonce = 12 bytes, ciphertext ≤ 256 KB, `id` a UUID, no duplicate ids in one
request, non-empty `items`).

**Tests:** 300-item round-trip; stale `baseRev` → `409` with current rows; concurrent PUTs → one
`200`, one `409`; empty `items` → `400`; `since` filters correctly; `deletedAt` round-trips.

**Accept:** the k6-lite curl script in `deploy/k6/sync.js` comment header replays by hand.

### SER4 — Auth hardening, quotas, rate limits (½ day)

**Deliver:** constant-time hash compare, `@fastify/rate-limit` with key generator (per key + per
IP), quota checks inside the CAS transaction, `413`/`422` mapping, `MOSAIC_TRUST_PROXY` handling
for `CF-Connecting-IP`.

**Tests:** wrong/missing key → `401`; 61 requests/min on one key → `429` with `Retry-After`;
5 001 items → `422`; 6 MB body → `413`; spoofed `X-Forwarded-For` ignored when proxy trust is off.

**Accept:** a loop of 70 requests shows `429`s and recovery after the window.

### SER5 — Rotation (½ day)

**Deliver:** `PUT /v1/account/key` — one transaction: lock account, replace the full item set,
bump `rev`, store `newKeyHash`. 6 MB body cap on this route only.

**Tests:** old key `401` afterwards; new key decrypts every row (assert with a known test key);
item ids and per-row revs preserved; tombstones preserved; a partial body is rejected (`400`)
rather than wiping rows.

**Accept:** rotate a 300-item account, then `GET /v1/state` with the new key returns 300 rows.

### SER6 — Pairing mailbox (½ day)

**Deliver:** `POST /v1/pair/mailbox` (auth, `pairId` = 64 hex chars, `box` ≤ 128 bytes, TTL capped
at `MOSAIC_PAIR_TTL`), `GET /v1/pair/mailbox/:pairId` (unauth, `UPDATE … RETURNING` single-use,
`410` for unknown/expired/used — uniform, no enumeration), per-IP claim limit.

**Tests:** happy path; expired; second claim → `410`; unknown id → `410`; oversized box → `400`;
malformed `pairId` → `400`; account delete cascades mailboxes.

**Accept:** two-device simulation in a test: deposit, claim, decrypt the sealed key with the test
secret.

### SER7 — GC and admin CLI (½ day)

**Deliver:** `db/gc.ts` + `admin.ts` (`delete <account-id>`, `gc`), plus `deploy/backup.sh` hooking
gc into the nightly job. Deleting expired mailboxes (1 h past TTL) and idle accounts
(`last_seen_at < now() - MOSAIC_GC_DAYS`), logging counts and ids truncated to 8 chars.

**Tests:** fixture accounts aged 350 / 365 / 380 days; only the two older are removed; mailboxes
past TTL removed; CLI exits non-zero on unknown id.

**Accept:** `pnpm admin gc` twice → the second run reports 0 deletions (idempotent).

### SER8 — Observability (½ day)

**Deliver:** pino with request ids and redaction, `/metrics` on localhost only, Prometheus scrape
config, Grafana dashboard JSON (RED + quotas + backup age), alert rules (5xx, p95, disk, backup
age, readyz), `/healthz` vs `/readyz` separation.

**Tests:** counters increment per route/status; metrics endpoint refuses external binding in prod
config.

**Accept:** `docker compose --profile observability up`, dashboard shows traffic from one curl.

### SER9 — Deploy, DR, load (1–2 days)

**Deliver:** multi-stage `Dockerfile` (distroless Node 22, non-root, read-only FS), `compose.prod.yaml`
(postgres, migrate one-shot, api, caddy, tunnel sidecar), `Caddyfile` (timeouts, body cap, headers),
pgBackRest WAL archiving + nightly dump, `/licenses` runtime dependency notices, `k6/sync.js`, the six
runbooks, status-page notes.

**Tests/checks:** image < 200 MB; `docker compose down && up` keeps data; **promotion drill**:
restore the dev dump into a clean VPS-class host, switch the tunnel/dns, verify item counts, and log
it in `server/deploy/runbooks/restore.md`; k6 p95 < 150 ms on the production class.

**Accept:** a fresh host can be brought up from the runbook alone; the drill document has a date,
duration and the item counts before/after.

---

## 8. CI

`.github/workflows/server.yml` (path filter `server/**`, `shared/**`):

1. `pnpm install --frozen-lockfile`, `pnpm typecheck`, `pnpm lint`.
2. Postgres service container; `pnpm migrate` against it; `pnpm test`.
3. `pnpm openapi:check` (fails if `shared/openapi.yaml` is stale).
4. `docker buildx build --platform linux/amd64,linux/arm64` (build only on PRs).
5. Trivy scan + SBOM (syft) on tags.
6. On `api/v*` tag: push to GHCR with semver + `latest`.

No deployment step from CI in v1 — deploys are the runbook (`docker compose pull && up -d`), which
is honest for a single host and keeps secrets out of CI.

---

## 9. Subagent rules

- Touch only `server/**`. Never `shared/**`, `ios/**`, `android/**`, `docs/**`.
- `migrations/*` are immutable once referenced by a merged task; add a new file instead.
- Every route needs: schema validation, an error mapping, a test with the happy path **and** one
  failure path.
- Never log a key, `pairId`, ciphertext or plaintext payload. Log sizes and status codes.
- Never `console.log`; use the injected logger.
- No `any`, no non-null assertions on env values, no unhandled promise rejections.
- If a spec ambiguity appears, stop and record it in the task notes — do not invent protocol.

---

## 10. Definition of done (API)

- [ ] All nine tasks accepted, `pnpm test` green, no skipped tests.
- [ ] `shared/openapi.yaml` regenerated and matching the handlers.
- [ ] Rotation verified end-to-end (old key rejected, every row readable with the new key).
- [ ] Pairing TTL/single-use verified; a photographed QR is useless after the first claim.
- [ ] Deletion cascades; GC removes only 12-month-idle accounts.
- [ ] Quotas and rate limits proven by tests, not by inspection.
- [ ] Restore drill executed and logged; RPO/RTO measured, not claimed.
- [ ] Multi-arch image published; runs on the production class host.
- [ ] Runbooks complete enough for a cold start on new hardware.
- [ ] No infrastructure details, hostnames, or secrets in the repo.

---

## 11. Risks

| Risk | Mitigation |
|---|---|
| Trusting `X-Forwarded-For` behind the tunnel | explicit `MOSAIC_TRUST_PROXY`; test spoofing |
| A quota bypass by creating many accounts | accepted (anonymous, unguessable, small); monitor `accounts_total` |
| Rotation partially applied | single transaction + test that a partial body cannot wipe rows |
| Postgres on a small host | tuned config in `sync-service.md` §9; k6 gate before release |
| Node runtime patch burden | container image is the unit; rebuild monthly in the same deploy runbook |
| Accidental plaintext in logs | redaction in pino config + a test that asserts no `data`/`authorization` keys are logged |

---

## 12. Open items (do not block SER1)

1. **Hosting policy** (public vs invite-only) — decided at SER8–SER9.
2. **Domain and support alias** — needed for the privacy/ToS/deletion pages before store submission.
3. **Backup tooling**: pgBackRest is the plan; if it proves heavy on the target host, fall back to
   nightly `pg_dump` + WAL shipping with `wal-g` (same RPO/RTO contract).

---

## 13. Learning notes

Every task ends with a one-paragraph note in `docs/learning/<PHASE>.md` (concepts covered plus one
exercise), per `AGENTS.md` §9.

| Task | Concepts | Exercise |
|---|---|---|
| SER1 | Fastify plugins, Zod at the boundary, plain SQL migrations | add a route that requires auth and prove a missing header returns the typed error |
| SER2 | anonymous accounts, key hashes, constant-time comparison | create an account, then prove a wrong key is refused without a timing oracle |
| SER3 | state sync, CAS on `rev`, tombstones | force a 409 from two clients and replay the winning push |
| SER4 | quotas, transactions, rate limiting, proxy trust | push one item over the quota and prove the batch rolls back; then spoof `X-Forwarded-For` with trust off and on |
| SER5 | atomic rotation | rotate a key and prove the old one is refused while the items still decrypt |
| SER6 | pairing mailbox, TTL, single use | consume a pair code twice; the second must fail cleanly |
| SER7 | retention jobs, deletion, admin CLI | run the sweep against a 12-month-old fixture account |
| SER8 | observability, RED metrics, alerting | replay the k6 profile and explain the slowest endpoint from the metrics alone |
| SER9 | deployment, TLS edge, backups, DR | restore a dump into a fresh container and hit `/readyz` |
