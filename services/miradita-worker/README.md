# Miradita Worker service

Framework-free service providing authenticated synthetic Beszel and Homepage data. No upstream proxy, real account, database, private credentials, or app mock branch is used. `wrangler.jsonc` remains local-only; the separate `wrangler.reviewer.jsonc` prepares an isolated public service and information pages. Configuration in this repository is not deployment or native reviewer acceptance evidence. Actual availability and review receipts belong in the release tracker.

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
| POST `/api/collections/users/auth-refresh` | A valid token returns a new token and record.id; HTTP401 otherwise |
| GET `/api/collections/systems/records` | Two synthetic hosts, bounded page/perPage; perPage1 supports session validation |
| GET `/api/collections/system_stats/records` | Exact current system/type1m filter, sort=-created, perPage up to 60; varying minute-aligned history |
| GET `/api/services` | One group, overview Beszel, selected-host Beszel, customapi queue |
| GET `/api/services/proxy` | Exact known group/service/index; endpoint=systems for Beszel; no arbitrary forwarding |
| GET `/synthetic/deployment` | Synthetic DeploymentConfiguration, fixture provenance and request-origin endpoints |
| GET `/api/health` | Synthetic provenance |

**Every Worker API GET requires Authorization**; the separate reviewer static pages are anonymous. Board, proxy and deployment routes accept explicit HTTP Basic for the dedicated synthetic account, or a raw/Bearer session token. Direct Beszel collection and health routes accept session tokens only. Anonymous and malformed requests fail. Password login remains the direct Beszel entry point. All responses use no-store and synthetic provenance. Data is bounded to two hosts and 60 samples each; titles say DEMO.

The opt-in production Swift integration is implemented against disposable loopback workerd, without a mock client branch, covering: protected deployment/board/three sources, typed Homepage Beszel projections, queue values, retained source documents, import evidence, 503 recovery, credential correction, remembered new-client restoration and Forget. The independent BeszelClient contract exercises password login, validation, two hosts with 60 history samples, restore and sign-out. This is synthetic production-client integration, separate from native UI and physical TV acceptance. See [testing](../../docs/testing.md) for evidence categories and candidate verification status.

From the repository root, after `npm run check` has generated the ignored bundle, run `MIRADITA_LOCAL_WORKER_TEST=1 swift test --scratch-path .build/package-tests --cache-path .build/package-cache --filter OperationalSourceAuthorizationIntegrationTests`. Respect the local storage policy; where applicable, invoke this checkout’s reviewed `tools/build.py` guard with external scratch/cache/log paths. Hosted CI uses portable commands. The runner supplies public synthetic fixture values in memory; it never reads private credentials. The helper starts loopback only and disposes workerd after the test.

No arbitrary history ranges, containers, SSO/MFA or real Homepage server-side superuser authentication is emulated. This does not prove compatibility with actual Beszel or Homepage deployments.

HMAC-SHA256 session tokens expire in 24 hours and survive service-instance replacement with the same signing key. Password comparison hashes both sides then uses timing-safe fixed-length comparison. Forget is app-local deletion; no individual server-token revocation exists. Signing-key rotation invalidates all sessions; password rotation alone does not. No request/password/token logging is implemented. Bodies have a streamed 4 KiB cap.

## Isolated reviewer deployment

`wrangler.reviewer.jsonc` targets only `miradita-reviewer-sandbox`, using the existing Worker entry point and Cloudflare Static Assets. It enables workers.dev, disables preview URLs, Workers application logs and traces, and binds `REQUEST_LIMITER` at 120 API requests per 60 seconds per IP per Cloudflare location. The account-neutral rate limiter namespace is `2026101701`; the deployment owner must verify that no unrelated binding in the selected account uses it. Rate limiting is approximate and does not impose a spending cap. Public pages bypass Worker API authentication and limiting; API routes still require their existing authorization. Missing public enablement or limiter fails closed with 503, and a denied limiter decision returns 429.

Assets are matched first: `/`, `/support`, `/privacy`, and `/reviewer` serve the plain HTML files in `public/`. Unknown paths fall through to the Worker, with no SPA fallback. Anonymous unknown API requests retain 401; an authenticated session receives the existing JSON 404. The approved logo is copied unchanged from `docs/branding/miradita-logo.svg`. Only `public/` is uploaded as static assets; never put review credentials, private contacts, deployment receipts, or generated environment files there.

The release owner is responsible for selecting the already authorized personal Cloudflare account through private CLI configuration, verifying the exact unused Worker/hostname, current plan and quota, and privately provisioning dedicated `SYNTHETIC_PASSWORD` and `SESSION_SIGNING_KEY` secrets. Account IDs and secrets must stay out of tracked files, command arguments and logs. Do not reuse credentials from another environment. No domain, DNS, plan, grant, database or unrelated Worker change is part of this deployment. The default local config must remain private to loopback.

After dependencies are present, these package commands check the prepared service without publishing it:

```sh
npm test
WRANGLER_SEND_METRICS=false WRANGLER_LOG_PATH=.wrangler/logs npm run check:reviewer
npm run verify:sandbox -- --origin https://miradita-reviewer-sandbox.abbierman101.workers.dev
# Optional authenticated check (never pass the password on argv):
MIRADITA_SANDBOX_PASSWORD='...' npm run verify:sandbox -- --origin https://miradita-reviewer-sandbox.abbierman101.workers.dev
```

The release owner then verifies actual static routing through local Wrangler and the exact public HTTPS deployment: anonymous HTML pages; protected anonymous/wrong/valid API requests; two hosts and 60-point histories; all three Basic-authorized source proxies; unsupported writes; JSON unknown API responses; and binding readback. A dry run or an in-memory unit test does not establish public availability or native UI acceptance. See the [release readiness tracker](../../docs/release/release-readiness.md) for accepted evidence and remaining gates.

## Reviewer setup and source JSON

The simplest path is **Try the demo**, the app’s built-in offline dashboard. Connected Beszel uses the public service origin and dedicated credentials entered in **Settings → Beszel sign-in**. No Tailscale or personal account is needed for the reviewer service. The public `/reviewer` page gives the detailed build-1 controls; actual service address and credentials go in Apple’s private review fields.

Homepage is a supplemental, separate connection. The existing authenticated `GET /synthetic/deployment` returns credential-free `DeploymentConfiguration` JSON with `boardURL` and every source endpoint rebased to the exact request origin. The release owner retrieves it privately using the dedicated Basic or session authorization and supplies the JSON alongside the private review information. It defines DEMO systems, DEMO server and DEMO queue; no duplicate public schema or app bootstrap endpoint is added.

For the Apple TV text field, use compact, single-line source JSON. In the app, paste that document into **Dashboard setup → Configure sources → Advanced: source JSON → Source JSON**, then **Save sources**. In **Source credentials**, choose the service origin, HTTP Basic, dedicated username/password, and assign Homepage board plus all three sources; **Save connection**. Return to **Preview current Homepage**, inspect the preview/coverage, and choose **Review import choices**, select the desired cards and finish the import. The dashboard’s **HTTPS configuration URL** reads a layout `DashboardConfiguration`; it is not source onboarding, does not accept the protected deployment document, and does not install credentials. Beszel sign-in does not authorize Homepage sources. Root must verify these instructions in the ordinary uploaded native candidate before submission.

## Privacy, availability and retirement

The app uses native URLSession, local configuration stores and Keychain for remembered credentials; it has no advertising or third-party analytics SDK. Users’ own server operators govern requests sent to those configured servers. The isolated reviewer service has no database or upstream proxy, and the Worker implements no request/password/token logging. The reviewer config explicitly disables application logs and tracing. Cloudflare still handles transport, request IP addresses, rate-limit keys, and provider operational/security telemetry. This is not a claim of zero provider logging or automatic deletion of personal information. Before publication, the release owner records actual plan/quota and provider logging/retention observations in private deployment evidence, and verifies that the published privacy policy matches the deployed settings.

Public support, privacy and beta feedback use the approved publisher contact **admin@biermancollective.com**. The public pages ask users to omit credentials and private server content from email. The private review phone and personal review contact must remain only in Apple’s private fields. Mailbox delivery has not been independently tested; do not claim a guaranteed response time.

The release owner keeps the service reachable throughout App Review and records an explicit support end date or continuing ownership in the release tracker. There is no automatic expiry. Verify its accepted HTTPS/API flow after deployment changes and when responding to reviewer access reports; no bespoke monitoring or retry system is introduced.

For an urgent API shutdown, change `ENABLE_PUBLIC` to `false` only for this isolated reviewer deployment and publish that config under the verified account/Worker target. Confirm API 503 and continued anonymous support/privacy access. This preserves public information assets while disabling the synthetic API. To invalidate all issued sessions, rotate only this service’s signing secret through a protected secret workflow; password rotation alone does not revoke sessions. Coordinate any credential change with Apple’s private review notes.

After the owner-defined support period, retire only the isolated reviewer Worker, with its exact name/account verified first. Preserve working support/privacy destinations required by the listing; move and verify those destinations before retiring the hosting Worker. Record retirement and any changed Apple metadata. Never delete unrelated Workers, account-level resources, local engineering state, or signing material as cleanup.

These commands describe available checks, not a final accepted export receipt. The current source package checkpoint has four expected opt-in skips; do not count a skipped integration as a pass. The final exported commit and proposed hosted CI remain pending. Confirm the named Swift integration executes and passes rather than skips. Final candidate/CI references are recorded in the repository testing documentation when available.
