# Mosaic Sync Service — Spec

A small, self-hostable sync API for the Mosaic apps. The apps are fully offline-first; sync is
**optional**, and joining it means creating an **anonymous account** on the server: no email, no
password, no name. The server stores encrypted item blobs it cannot read, keyed by an account
whose only credential is a 256-bit sync key held on the devices.

Status: spec. Code lives in `server/` (milestones SER1–SER9). Nothing in IOS0a–IOS8a depends on
it; IOS8b and IOS10 do.

Related: `docs/architecture.md`, `docs/data-contract.md`, `docs/ios-plan.md` §5.5.

---

## 1. Goals and non-goals

**Goals**

- Optional multi-device sync for one collection, across iPhone and Android, without accounts in
  the usual sense: no email, no password, no profile.
- Survive long offline periods; converge deterministically on reconnect.
- Leak nothing on server compromise: payloads are encrypted client-side, including during
  device pairing.
- Run on a 2 vCPU / 4 GB class host behind an edge tunnel, at negligible cost.
- Be small enough to read in an afternoon: eight endpoints, three tables.

**Non-goals**

- Sharing a collection between people; collaboration; CRDTs.
- Server-side search, recommendations, or reading item content.
- Push notifications, guaranteed background sync, websockets.
- A device list, sessions, revocation lists, or login screens.
- OAuth, billing, multi-region, passkey recovery.

---

## 2. Threat model

| Asset | Adversary | Mitigation |
|---|---|---|
| Collection content | server operator, server compromise, stolen disk/backup, edge provider | client-side AES-256-GCM; the server stores opaque blobs |
| Sync key | server compromise | never stored raw: only `SHA-256(key)`; never logged |
| Sync key during pairing | edge/server observer | the unlocking secret `S` exists **only inside the QR**; the server sees `SHA-256(S)` and a sealed box |
| Access to an account | scanner/guesser | 256-bit keys and 256-bit pairing ids; constant-time hash lookup; per-IP + per-key rate limits |
| Key in transit | passive network | TLS only, HSTS, no plaintext listener |
| Key at rest | device theft | Keychain / Keystore, `…AfterFirstUnlockThisDeviceOnly`; not in backups |
| Stale write overwriting new data | stale client | `baseRev` compare-and-swap → `409` → re-merge |
| Integrity / row substitution | malicious server | AES-GCM with `itemId` as additional authenticated data; pairing box bound to `S` |
| Abuse / disk exhaustion | anyone with a key | quotas, body caps, per-IP limits, 120 s pairing TTL |
| Account resurrection after deletion | stale client | deleted accounts return `401`; the client drops its key and reports "account no longer exists" |
| Loss of key | user | no recovery by design; stated at creation and in pairing; export is data-only |

Accepted: single host, no HA, no ECC. RPO/RTO are specified in §9.

---

## 3. Cryptography

### 3.1 Persistent material

```
K          = 32 random bytes, generated on device           (base64url, 43 chars)
key_hash   = SHA-256(K)                                    (only this reaches the server)
enc_key    = HKDF-SHA256(ikm = K, salt = account_id, info = "mosaic/payload/v1", 32)
             (salt = the UTF-8 bytes of the account UUID string, as the API returns it)
```

- `Authorization: Bearer <K>`; the server hashes and looks up `key_hash`.
- Item blobs: AES-256-GCM, 12 random bytes nonce, `AAD = "mosaic/v1" + 0x00 + itemId`.
- Encrypted contents: `{ status, createdAt, modifiedAt, detailState, payload }`.
  Clear metadata: `id`, `rev`, `updatedAt`, `deletedAt`, `enc` (`"gcm1"`), `nonce`, `data`.
- `deletedAt` stays clear so the server can count live items and GC. It reveals *that* something
  was deleted, never what.

### 3.2 Key rotation (re-key, atomically)

Because item blobs are encrypted with a key derived from `K`, rotating the key **must re-encrypt
the data**. A hash swap alone would leave the server holding ciphertext nobody can open. So
rotation is one atomic request:

```
PUT /v1/account/key            (authenticated with the OLD key)
{ "newKeyHash": "<hex>",
  "items": [ { id, updatedAt, deletedAt, enc, nonce, data }, … ] }   // full set, re-encrypted with the new key
```

Server, in one transaction: lock the account, validate quotas, replace the item set (the client
sends every live row **and** every tombstone), bump `rev`, store `newKeyHash`. Replaced rows keep
their revs; only the account rev and `key_hash` change.

- Account id, creation date and item identity are preserved.
- Other devices immediately get `401` and show "the sync key was rotated on another device —
  re-pair". They hold only the old key, which can no longer decrypt anything, so this is correct
  rather than cosmetic.
- A lost device's key stops working at that instant. This is the **only** revocation mechanism,
  because there is no device list.
- Body cap for this endpoint is 6 MB (the account's whole encrypted set), not the usual 2 MB.
- Response: `200 { "rev": <new rev> }`; the client stores it as its new `since`/`baseRev`.
- The client warns before rotation: "All other devices must re-pair. This cannot be undone."
- The client refuses to rotate while conflict decisions are pending (`data-contract.md` §5.1), so
  rotation can never silently push this device's version of an unresolved item.


### 3.3 Pairing (blind mailbox)

```
S         = 32 random bytes                    (lives only in the QR)
pairId    = hex(SHA-256(S))                    (the only identifier the server sees)
pairKey   = HKDF-SHA256(ikm = S, info = "mosaic/pair/v1", 32)
box       = AES-256-GCM(pairKey, K)            (the sync key, sealed for one pairing)
```

1. Primary device: `POST /v1/pair/mailbox { pairId, box, ttl: 120 }`, authenticated with `K`.
2. It displays `mosaic://pair?v=1&id=<pairId>&k=<base64url(S)>&s=<server>` as a QR, with a
   countdown and the warning "make sure nobody can see this screen". `id` is the hash, `k` is the
   secret `S`, and `s` is the server base URL so a self-hosted server pairs without extra
   configuration.
3. Secondary device scans it (system camera or in-app), calls
   `GET /v1/pair/mailbox/{pairId}` (unauthenticated, single-use, TTL), receives `box`,
   derives `pairKey` from `S` (which it read from the QR) and decrypts `K`.
4. It stores `K` in the Keychain/Keystore, then `GET /v1/state` and merges.

Why this shape: the server never sees `S`, so it cannot derive `pairKey`, so it cannot read the
box — zero-knowledge survives pairing. A photographed QR is worthless after the first claim or
after 120 seconds. No public-key crypto is needed; HKDF + AES-GCM are already in both clients.

**Provisioning paths (all ship in v1):**

| Path | When |
|---|---|
| QR → system camera → deep link | normal case; needs no camera permission in the app |
| Copy pairing text on primary, paste on secondary | no camera, desktop, accessibility |
| In-app QR scanner | system camera doesn't offer the open action |
| Reveal sync key (confirmation + warning) | pairing endpoint broken; clipboard risks are spelled out |
| Enter sync key manually | secondary device; the client calls `GET /v1/account` with `K` to learn its `account_id` (the HKDF salt) before deriving `enc_key` |
| Export → import | no access to a paired device (data only, never the key) |

Any paired device can add another; there is no primary/secondary hierarchy.

---

## 4. Accounts and lifecycle

### 4.1 Creation (explicit consent)

`POST /v1/account` with a key the client just generated. No account is created implicitly by
syncing. The app shows this before the call:

> **Sync is optional.** Your collection works fully offline without an account.
>
> If you create an anonymous account:
> - Your items are **encrypted on this device** before upload. The server cannot read them.
> - There is **no email, password or name** — only an anonymous account ID and a sync key on your devices.
> - Your server copy is kept **only while you use it**. If no device syncs for **12 months**, it is
>   deleted. The app warns you 30 days before.
> - **Losing the sync key means losing the server copy.** Pair a second device or export a backup.
> - You can delete the account and everything on the server **at any time**.
>
> `[ Create anonymous account ]`  `[ Not now ]`  Privacy policy

The same retention sentence appears in Settings → Sync, and the 30-day warning is shown both
there and as a banner in the collection when fewer than 30 days of inactivity remain before the
12-month deletion.

### 4.2 Lifecycle

| Event | Server behaviour | Client behaviour |
|---|---|---|
| First `POST /v1/account` | row created, `rev = 0`, `last_seen_at = now()` | key stored, account ID shown and copyable |
| Any authenticated call | `last_seen_at = now()` | — |
| `PUT /v1/account/key` | hash + all items replaced atomically | key replaced locally; other devices 401 → re-pair |
| `DELETE /v1/account` | cascade delete items; immediate | key removed, items kept locally, sync disabled |
| 30 days before deletion | nothing | warning shown in Settings and as a banner |
| 12 months idle | nightly GC deletes account + items (logged) | next call gets `401` "account no longer exists" |
| Account deleted | subsequent `401` | drop key, tell the user, never crash |

### 4.3 Deletion paths

1. **In-app** (authenticated): Settings → Sync → *Delete account and server data*. Immediate.
2. **Public deletion page** (required by Google Play for apps with accounts): explains the in-app
   path and, for users who cannot open the app, how to contact support quoting the account ID.
   Honouring a request by account ID is safe here — the server cannot read anything, the ID is an
   unguessable UUID, and deleting it grants no access to anyone else's data.
3. **Operator CLI**: `mosaicd admin delete <account-id>` and `mosaicd admin gc`. No HTTP admin
   surface. Every invocation is logged.

---

## 5. HTTP API

Base: `https://<host>/v1`. JSON only. All routes require the bearer key except `/healthz`,
`/readyz` and the pairing claim.

| Method | Path | Auth | Purpose |
|---|---|---|---|
| `POST` | `/v1/account` | new key | create the account |
| `GET` | `/v1/account` | key | account id, counts, `last_seen_at` |
| `PUT` | `/v1/account/key` | old key | rotate: `newKeyHash` + full re-encrypted item set (atomic) |
| `DELETE` | `/v1/account` | key | erase account + items |
| `GET` | `/v1/state?since=<rev>` | key | rows with `rev > since` |
| `PUT` | `/v1/state` | key | CAS upsert (`baseRev`) |
| `POST` | `/v1/pair/mailbox` | key | deposit a sealed key |
| `GET` | `/v1/pair/mailbox/{pairId}` | none | claim it (single-use, TTL) |
| `GET` | `/healthz`, `/readyz` | none | liveness / readiness |

`POST /v1/account` is idempotent on the same key: the first call returns `201`, a repeat returns
`200` with the same body. The body is `{ "id": "<uuid>", "createdAt": …, "items": 0, "bytes": 0,
"lastSeenAt": … }`. **The client stores `id`**: it is the HKDF salt for `enc_key` (§3.1) and must
survive restarts, or the account's data becomes unreadable.

`GET /v1/state?since=<rev>` returns `200 { "rev": <account rev>, "items": [ … ] }`. The client
stores `rev` as the next `since` **and** as the `baseRev` of its next push — it never derives the
account rev from the returned rows. `PUT /v1/state` with an empty `items` array is `400`; a
keepalive is `GET /v1/account`.

`PUT /v1/state`:

```json
{
  "baseRev": 42,
  "items": [
    { "id": "fafe8b42-a4cd-5f79-931d-bb5bd71e2732", "updatedAt": 1765219250.0,
      "deletedAt": null, "enc": "gcm1", "nonce": "MDEyMzQ1Njc4OWFi", "data": "9xHk…" }
  ]
}
```

- `200 {"rev": 43, "applied": 7}`; `409 {"rev": 45, "items": […]}` → merge, retry ≤ 3 with
  backoff + jitter, then surface "sync failed, will retry". The `409` items are the rows the push
  missed (`rev > baseRev`) — the same set a `GET ?since=baseRev` returns.
- The server assigns `rev = account.rev + 1` inside one transaction (`SELECT … FOR UPDATE`) and
  stamps every row in the request with it. Rows are upserted by `id`; a stale write is rejected by
  `baseRev`, not by per-row revs (the request carries none).
- Rows with a pending conflict are not uploaded until the user decides (`data-contract.md`
  §5.1); the push carries everything else.
- On `200`, the client stamps the pushed rows with the returned `rev` and clears their `dirty`.
- The client skips `PUT` when the merged set equals the remote set (no rev churn).

Pairing:

```json
POST /v1/pair/mailbox      { "pairId": "<hex sha256>", "box": "<b64>", "ttl": 120 }
                           -> 201 { "expiresAt": 1765219370 }
GET  /v1/pair/mailbox/{pairId} -> 200 { "box": "<b64>", "accountId": "…" }
                                 410 { "error": { "code": "PAIRING_EXPIRED_OR_USED" } }
```

Errors are `{"error":{"code","message"}}` with stable codes. Status: `400` malformed, `401` bad
key, `409` conflict, `410` pairing gone, `413` body/quota, `422` too many items, `429` rate
limited (`Retry-After`), `503` DB down.

Caps: body 2 MB, 5 000 live items per account, 256 KB per item ciphertext (tombstones are stubs,
`data-contract.md` §5.2).

`shared/openapi.yaml` is generated from the Zod schemas and is the source of truth; CI lints it
and asserts handlers match it.

---

## 6. Postgres schema

```sql
CREATE EXTENSION IF NOT EXISTS pgcrypto;           -- gen_random_uuid()

CREATE TABLE account (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    key_hash     bytea NOT NULL UNIQUE,            -- SHA-256(sync key), never the key
    rev          bigint NOT NULL DEFAULT 0,
    items        integer NOT NULL DEFAULT 0,
    bytes        bigint NOT NULL DEFAULT 0,
    created_at   timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE item (
    account_id uuid NOT NULL REFERENCES account(id) ON DELETE CASCADE,
    item_id    text NOT NULL,
    rev        bigint NOT NULL,
    updated_at double precision NOT NULL,
    deleted_at double precision,
    enc        text NOT NULL,
    nonce      bytea NOT NULL,
    data       bytea NOT NULL,
    PRIMARY KEY (account_id, item_id)
);

CREATE INDEX item_rev ON item (account_id, rev);

CREATE TABLE pair_mailbox (
    pair_id    text PRIMARY KEY,                   -- hex SHA-256(S)
    account_id uuid NOT NULL REFERENCES account(id) ON DELETE CASCADE,
    box        bytea NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL,
    claimed_at timestamptz
);

CREATE INDEX pair_expiry ON pair_mailbox (expires_at);
```

Three tables. No device table, no session table, no user table.

`account.items` counts live rows (`deleted_at IS NULL`); `account.bytes` sums the ciphertext of
live rows. Tombstones are rows too, but they carry a stub payload (`data-contract.md` §5.2) and do
not consume the byte quota.

`PUT /v1/state` transaction: lock the account row (`FOR UPDATE`), validate quotas, bump `rev`,
upsert items with the new rev, update `items`/`bytes`/`last_seen_at`.

Claim transaction: `UPDATE pair_mailbox SET claimed_at = now() WHERE pair_id = $1 AND
claimed_at IS NULL AND expires_at > now() RETURNING box, account_id` — one statement, atomic,
single use.

Queries are plain SQL with `pg`; `sqlc` equivalents do not exist in the Node ecosystem and an ORM
would hide exactly what this project is meant to teach.

---

## 7. Quotas, retention and rate limits

| Limit | Value | Enforcement |
|---|---|---|
| Live items per account | 5 000 | `422` |
| Stored bytes, live rows | 5 MB | `413` |
| Request body | 2 MB | `413` before parsing |
| Requests per key | 60/min | `429` |
| Requests per IP | 600/min | `429` |
| Pairing TTL | 120 s | `410` after |
| Pairing claims per IP | 20/min | `429` |
| Expired pair mailboxes | deleted after 1 h | nightly job |
| Inactive accounts | deleted after 12 months (365 days) | nightly job, logged, with in-app warning 30 days before |

---

## 8. Observability

- **Logs** (`pino`, JSON to journald): `ts, level, req_id, route, status, duration_ms,
  account_prefix (8 chars of id), bytes`. Never keys, never payloads, never `pairId` values.
- **Metrics** (`/metrics`, localhost only): `http_requests_total{route,code}`,
  `http_request_duration_seconds`, `sync_conflicts_total` (409 CAS rejections), `sync_bytes_total`,
  `auth_failures_total`, `accounts_total`, `items_total`, `pairing_claims_total`,
  `db_pool_in_use`, `backup_age_seconds`.
- **Alerts**: 5xx > 1 % for 5 min; p95 > 500 ms for 10 min; disk < 20 %; backup > 36 h;
  `readyz` failing for 3 min; auth-failure spike (possible key guessing).
- **Dashboard** committed as JSON in `server/deploy/grafana/`.

---

## 9. Deployment, backups, capacity

Topology: `clients → edge tunnel (TLS) → Caddy → mosaicd (Node 22, distroless) → Postgres 17`.
Compose services: `postgres`, `migrate` (one-shot), `api`, `caddy`, profile-gated
`prometheus`/`grafana`.

- Multi-arch image (`linux/amd64`, `linux/arm64`) on GHCR, semver tags, SBOM, Trivy scan.
- Host requirement: **x86-64-v2 or arm64**, 2 vCPU, 4–8 GB RAM, SSD. (Stated as a requirement;
  actual machines live in a private ops note.)
- Postgres on that class: `shared_buffers=512MB`, `effective_cache_size=3GB`, `work_mem=16MB`,
  `max_connections=40`.
- Configuration lives in `docs/server-plan.md` §5 (env table), including the proxy-trust flag needed
  for per-IP limits behind the tunnel. The DB password comes from a compose secret, never git.
- Runbooks in `server/deploy/runbooks/`: `deploy`, `rollback`, `restore`, `key-rotation`,
  `disk-full`, `abuse`.

**Backups / DR:** WAL archiving continuously to object storage → RPO ≤ 15 min; nightly `pg_dump`
(14 daily, 4 weekly) → fallback RPO 24 h; RTO ≤ 1 h on a same-class host. **Monthly restore drill**
into a scratch container: restore, compare `accounts_total`/`items_total`, decrypt one item with a
test key, append date + duration to `server/deploy/runbooks/restore.md`. Backups are ciphertext; still
encrypt the archives and keep them off-host.

**Capacity:** k6 profile (50 VUs, 300 items/account, 80 % `GET ?since`, 20 % `PUT` with 5 changes,
1 min ramp + 5 min hold) on the dev host. Targets on the production class: p95 < 150 ms,
0 errors, Postgres CPU < 60 %. Record in `docs/performance.md`.

---

## 10. Testing

| Layer | What |
|---|---|
| Unit | quota math, rev allocation, error mapping, constant-time key lookup, GC selection, TTL expiry |
| HTTP | `fastify.inject()` against a real Postgres in CI, using request/response pairs generated from the Zod schemas |
| Crypto | payload round-trip, AAD mismatch rejected, nonce uniqueness, pairing box round-trip |
| Rotation | old key rejected, new key decrypts every row, item identity preserved, atomic (no window where the account has mixed-key data) |
| Pairing | happy path, expired, double claim, wrong `S` (decrypt fails), `pairId` unknown |
| Concurrency | two clients racing `baseRev` → exactly one `200`, one `409` |
| Contract | the same `shared/fixtures/merge/*` vectors the apps run, plus a Node-driven end-to-end sync |
| Client conflicts | staged conflict vectors: dirty vs newer remote never auto-merged; keep-local wins on the next push; keep-remote adopts the staged row; rotation refused while a decision is pending |
| Deletion | account delete cascades; rotated key rejects the old key; deleted account returns `401` |
| Load | k6 as in §9 |
| DR | restore drill script, monthly |

CI: `tsc --noEmit`, ESLint/Biome, `vitest run`, `npm audit`/`pnpm audit`, OpenAPI lint, image build
+ Trivy, push on tags. `contract.yml` runs when `shared/**` changes.

---

## 11. Milestones

### SER1–SER3 — Storage + API (a weekend)

Postgres in compose, migrations, `POST/GET/DELETE /v1/account`, `GET/PUT /v1/state` with CAS,
error mapping, handler tests with a fixed test key.

**Accept:** a 300-item state pushes and pulls via curl; stale `baseRev` → `409`; delete cascades;
`vitest` green; `docker compose up` works on the Mac.

### SER4–SER7 — Auth, crypto, pairing, quotas (a weekend)

Key hashing + bearer auth, rotation, pairing mailbox (deposit/claim/TTL/single-use), quotas,
rate limits, 12-month GC, admin CLI.

**Accept:** wrong key `401`; rotation invalidates the old key, keeps every item and leaves no
mixed-key rows; pairing works
between two simulators and fails after 120 s or a second claim; over-quota `413/422`; 61 req/min
`429`; GC removes only 12-month-idle accounts; a Swift test binary syncs against the local server.

### SER8–SER9 — Observability, deploy, DR (a weekend + a day)

Prometheus/Grafana as code, alerts, tunnel, multi-arch image, runbooks, WAL archiving, restore
drill, k6 baseline, status page.

**Accept:** live dashboard; induced 5xx fires an alert; data survives `compose down && up`; a
full restore into a clean host is executed and logged; k6 meets targets on the production class.

---

## 12. Learning ladder

| Rung | Build | What it teaches |
|---|---|---|
| v0 | in-memory handlers + `inject()` | HTTP semantics, CAS, idempotency |
| v1 | Postgres + migrations + `FOR UPDATE` | schema, indexes, transactions, locks, containers |
| v2 | auth, rotation, pairing, quotas, GC | hashing, TTL, single-use tokens, abuse control, lifecycle |
| v3 | Prometheus/Grafana, CI, k6, DR | observability, SLOs, capacity reasoning, backups that work |

---

## 13. Privacy and terms (content, not legal advice)

Privacy page must state: what is stored (a SHA-256 of the key, the account UUID, encrypted blobs,
counts/sizes, IPs in logs for 7 days); what is not (no email, name, analytics, plaintext); the
12-month inactivity deletion and the in-app warning; immediate in-app deletion; that key loss is
unrecoverable; contact; AGPL source link.

Terms must state: best-effort single-host service, no warranty, no SLA, the sync key is the only
credential, the service may be discontinued, and export/import keeps data portable.

---

## 14. Open decisions

1. **Public or invite-only hosting.** The spec supports either. Public means advertising the
   endpoint and owning abuse handling; invite-only means the endpoint exists but isn't promoted.
2. **Domain and support alias** for the policy, ToS, deletion page and requests. Needed before
   store submission; not needed to build.
3. **Pairing hardening (v1.1):** an "approve on the primary" step would close the residual
   photograph-the-QR-within-120-seconds window. Deliberately deferred; the TTL + warning is the
   v1 posture.
