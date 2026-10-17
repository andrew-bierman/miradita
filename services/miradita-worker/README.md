# Miradita Worker service

Local-only, framework-free service providing authenticated synthetic Beszel and Homepage data. No upstream proxy, real account, database, private credentials, or app mock branch is used. No public service has been provisioned or deployed.

## Local verification

Use Node matching the lockfile engines (Wrangler and Miniflare require Node 22 or later). Install the locked dependencies; no Cloudflare account/API token is needed for these checks.

```sh
npm ci --cache ../../.build/miradita-worker-npm-cache
npm test
WRANGLER_SEND_METRICS=false WRANGLER_LOG_PATH=.wrangler/logs npm run check
node test/runtime-smoke.mjs
```

`check` bundles with `deploy --dry-run`; it never uploads. Tests supply synthetic bindings in memory and dispose the local runtime. Dependencies, bundle, logs and generated types are ignored. No Cloudflare account is needed.

Optional interactive serving: put dedicated synthetic `SYNTHETIC_PASSWORD` (at least 12 characters) and `SESSION_SIGNING_KEY` (at least 32 characters) into ignored `.dev.vars` with mode 0600, then `npm run dev`. Default identity is `synthetic@example.invalid`; `SYNTHETIC_EMAIL` can override it. No persistent credential was generated. Never reuse personal credentials or put secrets in command arguments. `SCENARIO` supports healthy, stale, empty, offline and auth-required as runtime bindings, not remotely mutable endpoints.

## Implemented contracts

| Route | Behavior |
|---|---|
| POST `/api/collections/users/auth-with-password` | JSON identity/password; token and record.id on success; HTTP400 on bad login |
| GET `/api/collections/systems/records` | Two synthetic hosts, bounded page/perPage; perPage1 supports session validation |
| GET `/api/collections/system_stats/records` | Exact current system/type1m filter, sort=-created, perPage up to 60; varying minute-aligned history |
| GET `/api/services` | One group, overview Beszel, selected-host Beszel, customapi queue |
| GET `/api/services/proxy` | Exact known group/service/index; endpoint=systems for Beszel; no arbitrary forwarding |
| GET `/synthetic/deployment` | Synthetic DeploymentConfiguration, fixture provenance and request-origin endpoints |
| GET `/api/health` | Synthetic provenance |

**Every GET requires Authorization**. Board, proxy and deployment routes accept explicit HTTP Basic for the dedicated synthetic account, or a raw/Bearer session token. Direct Beszel collection and health routes accept session tokens only. Anonymous and malformed requests fail. Password login remains the direct Beszel entry point. All responses use no-store and synthetic provenance. Data is bounded to two hosts and 60 samples each; titles say DEMO.

The opt-in production Swift integration is implemented against disposable loopback workerd, without a mock client branch, covering: protected deployment/board/three sources, typed Homepage Beszel projections, queue values, retained source documents, import evidence, 503 recovery, credential correction, remembered new-client restoration and Forget. The independent BeszelClient contract exercises password login, validation, two hosts with 60 history samples, restore and sign-out. This is synthetic production-client integration, separate from native UI and physical TV acceptance. See [testing](../../docs/testing.md) for evidence categories and candidate verification status.

From the repository root, after `npm run check` has generated the ignored bundle, run `MIRADITA_LOCAL_WORKER_TEST=1 swift test --scratch-path .build/package-tests --cache-path .build/package-cache --filter OperationalSourceAuthorizationIntegrationTests`. Respect the local storage policy; where applicable, invoke this checkout’s reviewed `tools/build.py` guard with external scratch/cache/log paths. Hosted CI uses portable commands. The runner supplies public synthetic fixture values in memory; it never reads private credentials. The helper starts loopback only and disposes workerd after the test.

No arbitrary history ranges, containers, SSO/MFA, token refresh or real Homepage server-side superuser authentication is emulated. This does not prove compatibility with actual Beszel or Homepage deployments.

HMAC-SHA256 session tokens expire in 24 hours and survive service-instance replacement with the same signing key. Password comparison hashes both sides then uses timing-safe fixed-length comparison. Forget is app-local deletion; no individual server-token revocation exists. Signing-key rotation invalidates all sessions; password rotation alone does not. No request/password/token logging is implemented. Bodies have a streamed 4 KiB cap.

workers.dev and previews are disabled; no account or routes are configured. Non-loopback requests also fail unless ENABLE_PUBLIC is explicitly enabled and REQUEST_LIMITER exists. This guard is not authorization to deploy. Public reviewer access remains a separate, unprovisioned release requirement; local tests do not make this service reachable by Apple reviewers. Account/hostname, authorization, availability, abuse/cost controls and retirement arrangements must be decided before any separate deployment.

These commands describe available checks, not a final accepted export receipt. The current source package checkpoint has four expected opt-in skips; do not count a skipped integration as a pass. The final exported commit and proposed hosted CI remain pending. Confirm the named Swift integration executes and passes rather than skips. Final candidate/CI references are recorded in the repository testing documentation when available.
