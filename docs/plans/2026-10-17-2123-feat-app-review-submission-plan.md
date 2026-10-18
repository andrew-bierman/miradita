---
title: Miradita App Review Submission - Plan
type: feat
date: 2026-10-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Miradita App Review Submission - Plan

## Goal Capsule

**Objective:** Apple reviewers can evaluate Miradita's connected features and receive an accurate, polished tvOS submission.

**Means:** Deploy the existing synthetic service with small public information pages, verify the current release's reviewer journeys, then complete and submit its existing App Store version (KTD1–KTD5).

**Authority:** Andrew authorized working reviewer access, polished metadata and App Review submission after verification. His contact details were supplied privately. Root owns deployment, browser, simulator, signing and submission; other contributors prepare source and evidence only.

**Execution profile:** Preserve the uploaded tvOS 1.0.0 (1), source `7386924ac7f481c17d41894b3ec93107641ac3a6`. Infrastructure/docs commits may advance the repository without changing that native candidate. Implementation is followed by focused verification, review and tracked publication.

**Stop conditions:** An unresolved required declaration, inaccessible reviewer flow, exposed private data, unavailable authorized deployment target, newly required payment/access grant, or a proven native defect prevents submission. Report the concrete blocker immediately; continue independent preparation.

---

## Product Contract

### Summary

Provide a public synthetic service for ordinary internet access and clear support, privacy and setup pages using Miradita's approved branding. Capture truthful current-release screenshots and supply verified reviewer instructions. Submit the existing tvOS version only after its saved information and connected journeys pass review.

### Problem Frame

The native candidate is processed in TestFlight, but that does not give Apple access to private monitoring servers. Current release documents remain drafts, required public destinations are absent, and existing screenshots predate the candidate's branding. Reviewers need a working path through the advertised connected capabilities without Tailscale, personal credentials or invented information.

### Requirements

**Reviewer access**

- R1. Reviewers can authenticate to dedicated synthetic Beszel and Homepage data over trusted public HTTPS without a private network or personal account.
- R2. Reviewer instructions follow controls available in build 1, distinguishing direct Beszel sign-in, separate Homepage source authorization/import and the account-free offline Demo.
- R3. The dedicated service exposes only invented data and preserves existing bounded authentication/read-only contracts; credentials and signing secrets never appear in public assets, source, screenshots or GitHub.
- R4. The service remains available through review and an owner-defined support period, with actual plan/quota and logging facts recorded before privacy claims are published.

**Store presentation**

- R5. Support/privacy destinations work publicly and describe the actual app, service and support handling with a monitored contact; the private review phone stays private.
- R6. Listing copy, screenshots, age/content rights, privacy answers and reviewer notes accurately describe this tvOS build and enabled capabilities.
- R7. Fresh screenshots show the ordinary current Release using clearly synthetic data and contain no private content or injected state represented as ordinary functionality.

**Submission and preservation**

- R8. Select existing Miradita tvOS 1.0.0 (1), record the saved metadata, submit App Review and verify Apple's resulting submission state.
- R9. Preserve the engineering app/data, existing signing setup, App Store identity, unrelated Cloud resources and repository privacy.
- R10. Keep external TestFlight Beta App Review and App Store review distinct; report the invited Gmail tester's actual availability without claiming an email was delivered or a build is ready prematurely.

### Acceptance Examples

- AE1. Given a reviewer outside the private network, valid dedicated Beszel credentials show two DEMO hosts with history; wrong credentials fail without echoing the password. Covers R1–R3.
- AE2. Given the supported source JSON and separately configured Basic credentials, Homepage preview/import produces the three synthetic sources; a layout-only Configuration URL is never described as full source onboarding. Covers R1–R3.
- AE3. Given all required saved fields and accepted access evidence, submitting sends the existing tvOS build to App Review; a draft or Ready for Review state alone is not completion. Covers R6, R8.

### Scope Boundaries

No native redesign, new app binary, signing rotation, Cloud workflow changes, private upstream proxy, universal provider parity, new platforms, Homarr enablement, iCloud, analytics, new database, paid plan upgrade or domain/DNS changes.

Considered and not built: a new onboarding URL/schema in the app, because this task preserves the uploaded candidate and the existing Advanced path is available; reopen only if actual reviewer testing proves it unusable. No bespoke monitoring/retry platform: provider deployment readback and bounded availability checks suffice for this isolated service. A per-IP limiter is not represented as a spending cap.

### Deferred to Follow-Up Work

General source onboarding improvements, broader accessibility/physical soak qualification and live provider parity remain separately tracked. These are not claimed complete by submission.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Reuse the native candidate.** Server/static/documentation additions remain independent of uploaded source7386924; a necessary native fix returns to an explicit new candidate/build cycle under R8–R9.
- KTD2. **One isolated existing-account Worker.** Use `miradita-reviewer-sandbox` on its verified available workers.dev hostname and existing plan, preserving the local-only config. Use the existing healthy `src/worker.mjs`, real limiter binding at 120 requests/60 seconds per IP, public-enable binding, previews/observability disabled and dedicated generated secrets. Existing authorization must suffice; account/name/quota availability are execution prerequisites, not assumptions that authorize broader access. Governs R1, R3–R4, R9.
- KTD3. **Small static assets, no web framework.** Serve plain HTML/CSS support, privacy and reviewer setup pages through Cloudflare's static asset routing before Worker fallback. Keep API paths on the Worker; avoid an SPA fallback swallowing API routes. Use the approved SVG with restrained plum/yellow styling and system type. Governs R5–R6.
- KTD4. **Document supported setup honestly.** The source URL field loads `DashboardConfiguration`, not `DeploymentConfiguration`. Supply exact origin-rebased credential-free source JSON through the reviewer setup page/attachment for Advanced source entry, followed by separate origin-scoped Basic credentials and import. Put the actual reviewer login only in Apple's private review fields. Governs R2–R3.
- KTD5. **Verify before submitting.** Store assets and API tests do not qualify native interaction. Root checks ordinary Release reviewer journeys on a fresh task-owned simulator and labels simulator, API, physical and TestFlight evidence separately. Choose manual App Store release after approval to avoid silently turning submission into public release. Governs R6–R8.
- KTD6. **Privacy follows observed behavior.** Verify platform logging/retention and actual app requests before final text/declarations. tvOS needs Apple TV Privacy Policy text in App Store Connect as well as the planned public page; the bundled manifest alone is insufficient. Governs R4–R6.

### High-Level Technical Design

```mermaid
flowchart TB
  A[Apple reviewer or customer] --> B[Public support privacy and setup assets]
  A --> C[Miradita tvOS build 1]
  C -->|Dedicated credentials over HTTPS| D[Isolated synthetic Worker]
  D --> E[Invented hosts history and Homepage sources]
  F[Private App Store review fields] -->|Credentials and verified steps| A
```

```mermaid
sequenceDiagram
  participant O as Release owner
  participant S as Synthetic service
  participant N as Current native candidate
  participant A as App Store Connect
  O->>S: Deploy verified isolated configuration
  O->>N: Check public connected and offline reviewer journeys
  O->>A: Save build-matched metadata and screenshots
  O->>A: Reopen and verify all required fields
  O->>A: Add for Review then Submit for Review
  A-->>O: Persisted submission status
```

### Assumptions

Existing Wrangler4.151.1 authentication reaches Andrew's personal account and a separate PackRat account. Root selects the personal account and verifies membership, unused name and plan/quota behavior before deployment; no new grant or paid change is allowed. Use `admin@biermancollective.com` for public support/privacy and beta feedback: the same legal publisher publishes it on its official PackRat listing, and Andrew expressly allowed the company contact. Mailbox delivery has not been verified. Private phone/contact facts are available to root and must not be copied into this plan or source. The supplied submission instruction authorizes review, while public release timing remains manually controlled under KTD5.

### Evidence and Constraints

Source audit: `services/miradita-worker/src/worker.mjs`, `wrangler.jsonc`, `test/worker.test.mjs`, `README.md`; `Sources/DashboardCore/DashboardConfiguration.swift`, `App/ConfigurationView.swift`, `App/PrivacyInfo.xcprivacy`; current drafts `docs/release/reviewer-guide.md`, `docs/release/release-readiness.md`. Private working audits: `.build/StoreSubmission/reviewer-deploy-proposal.md` and `.build/StoreSubmission/material-draft.md`. The latter are preparation evidence, not deployment or acceptance.

The official [submission flow](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app) governs U4. Apple's [privacy fields](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) shape KTD6. Cloudflare's [asset routing](https://developers.cloudflare.com/workers/static-assets/routing/worker-script/) and [rate limiter binding](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/) shape KTD2–KTD3. Installed Wrangler4.151.1 schema is the implementation-specific configuration authority.

---

## Implementation Units

### U1. Prepare isolated service and public information pages

**Goal:** Produce deployable review infrastructure and polished public destinations.

**Requirements:** R1, R3–R6, R9; KTD2–KTD3, KTD6.

**Dependencies:** None for implementation; verified account/hostname/quota and actual privacy/contact facts gate publication.

**Files:** Create `services/miradita-worker/wrangler.reviewer.jsonc`, `services/miradita-worker/public/index.html`, `support.html`, `privacy.html`, `reviewer.html`, `styles.css` and approved logo asset; modify `services/miradita-worker/README.md`, `test/worker.test.mjs`; create `test/reviewer-site.test.mjs`. Any concrete account values/secrets remain in ignored deployment material, not these tracked files.

**Approach:**

1. Extend the audit's isolated deployment shape under KTD2, leaving `wrangler.jsonc` local-only.
2. Add the static pages under KTD3 with accurate support/setup/privacy copy and a verified contact. Add only credential-free setup JSON if it simplifies exact Advanced entry under KTD4.
3. Preserve API behavior. Add focused public-enable/limiter configuration coverage and static content/link checks. Document deployment ownership, availability, platform logging and narrow disable/retirement procedure.

**Patterns:** Existing framework-free Worker, locked tooling, approved `docs/branding/miradita-logo.svg`; plain static content rather than a new package/runtime.

**Test scenarios:**

- An ordinary public asset request receives readable HTML without authentication, while anonymous protected API requests still return401.
- Public API requests without ENABLE_PUBLIC or real limiter binding fail503; a denied limiter decision returns429.
- Public healthy API with configured binding retains login/host/history/Basic authorization contracts, including wrong credentials and unsupported writes.
- Support/privacy/setup links resolve and published files contain no placeholders, private contact phone, tokens, passwords or real server content.
- An unknown API route reaches the existing API behavior, not a successful SPA HTML fallback.

**Verification:** Focused tests and actual local Worker/static runtime smoke pass; root sees no private data in the exact upload directory. No app/build change is required.

### U2. Deploy and accept real reviewer access

**Goal:** Establish usable public access through current candidate controls.

**Requirements:** R1–R4, R9; AE1–AE2; KTD1–KTD2, KTD4–KTD5.

**Dependencies:** U1; root's verified deployment target and dedicated secret setup.

**Files:** Update `docs/release/reviewer-guide.md`, `docs/release/release-readiness.md`, `services/miradita-worker/README.md`; keep redacted run receipts under `.build/StoreSubmission/`. Existing test references: `services/miradita-worker/test/worker.test.mjs`, `test/runtime-smoke.mjs`, `Sources/DashboardCore` production-client integration tests and existing normal Release UI tests; no new native production code.

**Approach:**

1. Root deploys only this isolated service via supported provider tools and privately supplies generated reviewer secrets.
2. Verify ordinary-internet TLS, headers, anonymous/wrong/valid authentication, two hosts, 60 samples each, all three operational proxies and exact public-origin URLs. Record binding readback without public flooding.
3. On a fresh task-owned normal Release instance, follow the precise Beszel and Advanced Homepage setup/import instructions. Exercise credential correction, Cancel/Save, remembered relaunch, Forget and return to healthy state; preserve existing engineering data under R9.
4. Replace draft access language only for actually accepted intervals and retain exact source/build/environment boundaries. Keep service available per R4.

**Execution note:** This is deployment and packaging integration; start with actual public HTTPS smoke, then native reviewer walkthrough. A passed API call cannot substitute for UI acceptance.

**Test scenarios:**

- Covers AE1. Wrong/correct login and restored session show intended failure/success without leaked credentials.
- Covers AE2. Homepage source definitions plus separate Basic authorization preview/import the overview, selected host and queue with synthetic labels.
- Cancel leaves prior state intact; Save survives relaunch; Forget removes only the tested saved sign-in and does not imply server-token revocation.
- Offline Demo remains available independently of connected setup, and returning restores the disposable layout appropriately.

**Verification:** Redacted API and current-candidate native reports explicitly say what passed, failed or was untested; a simulator result is labeled simulator. Any unusable advertised review path blocks U4 and is reported immediately.

### U3. Finalize listing, privacy and screenshots

**Goal:** Save a complete, truthful and visually reviewed tvOS listing.

**Requirements:** R5–R7, R9–R10; KTD1, KTD5–KTD6.

**Dependencies:** U1 for page content; U2 before final connected reviewer notes. Copy and screenshot preparation may proceed independently.

**Files:** Create `docs/release/store-listing.md`; update `docs/release/reviewer-guide.md`, `docs/release/release-readiness.md`; use existing `UITests/CleanReleaseDemoUITests.swift` capture route without app injections; private screenshots/field receipts remain `.build/StoreSubmission/`.

**Approach:**

1. Refine the material draft into concise tvOS-only listing copy. No unqualified Homarr/iCloud/cross-platform/accessibility/provider-completeness claims.
2. Root captures ordinary current Release demo originals on a new task-owned simulator. Inspect every chosen PNG for geometry, readable text, synthetic provenance and privacy; retain original dimensions and select useful overview/details.
3. Enter English U.S. copy, category, copyright/rights, actual age/content and privacy questionnaires, verified support/privacy destinations, Apple TV Privacy Policy text and private contact/credentials. Use Apple's standard terms unless a verified existing policy requires otherwise; do not invent legal/business facts.
4. Reopen saved fields and preview screenshots. Complete the separately required external TestFlight metadata using the same facts, with its first Beta App Review status treated separately under R10.

**Test expectation:** No new unit tests for copy or Apple form entry. Verify all public links over HTTPS, inspect actual rendered pages/screenshots at phone and desktop widths and keyboard navigation, and read back persisted Apple fields.

**Verification:** Saved listing and private reviewer fields match accepted U2 instructions and exact build; no red required fields or processing screenshots remain. Required contact facts are privately verified, not inferred from another product.

### U4. Submit and record Apple's actual status

**Goal:** Send the verified tvOS version for App Review and report the resulting state.

**Requirements:** R8–R10; AE3; KTD1, KTD5.

**Dependencies:** U2 and U3 accepted; no unresolved required form/declaration or reviewer access gate.

**Files:** Update `docs/release/release-readiness.md` and existing GitHub release tracker with redacted evidence; private submission receipts under `.build/StoreSubmission/`.

**Approach:**

1. Root confirms selected app/platform/version/build, manual release selection and exact saved listing/reviewer data against U3 receipts.
2. Use Add for Review, inspect the draft and then Submit for Review under existing authorization. Do not stop at adding a draft.
3. Reopen the submission and record Apple's persisted status/link/time and any required action. Separately submit the authorized external Beta App Review if still required for the additional tester, without conflating queues.
4. Report the actual outcome and only concrete remaining blocker/action. Preserve historical test qualifiers and do not claim physical/TestFlight execution that did not occur.

**Test expectation:** No code tests; actual App Store Connect state readback is the acceptance evidence.

**Verification:** Covers AE3. The tvOS version has a real submitted review item/status, rather than only draft/Ready for Review. External beta availability is reported from its own build/group status.

---

## Verification Contract

| Surface | Applicable checks | Completion evidence |
| --- | --- | --- |
| Worker contracts | Existing `npm test` plus focused U1 cases | Real execution, no skipped required cases |
| Worker package | Existing `npm run check` and `node test/runtime-smoke.mjs` | Locked bundle and runtime pass, not a deployment claim |
| Static assets | `test/reviewer-site.test.mjs` plus real local/deployed asset routing | Public pages readable; API remains protected |
| Public service | Root-owned confidential HTTPS harness and binding readback | Trusted TLS and accepted AE1–AE2 API results, redacted |
| Native candidate | Root-owned ordinary Release flow; existing clean simulator capture route | Exact source/build, UI results and actual reviewed originals |
| Store forms | Reopen saved metadata, screenshots, privacy/contact and build selection | Correct persisted fields, no unresolved Apple validation errors |
| Submission | Existing official Add for Review then Submit for Review flow | Real submitted item and persisted Apple status/link |

Do not rerun unrelated native builds, broad tests or Cloud pipelines merely for documentation. Any changed behavior must receive appropriate targeted checks before publication. Source changes stay reviewable in the existing tracked work; the uploaded native source identity stays KTD1's candidate unless a proven defect requires a new cycle.

---

## Definition of Done

- U1's isolated configuration/static pages are codified and reviewed without secret or private-data publication.
- U2's connected service and supported current-candidate reviewer journeys have accepted, accurately scoped evidence.
- U3's public destinations, current screenshots and saved Apple fields are complete, consistent and truthful.
- U4's existing tvOS version is actually submitted and Apple's status is verified; external beta progress is separately reported.
- No abandoned implementation, unrelated resource changes, engineering-data changes or signing regeneration remain.
- Release trackers preserve prior evidence boundaries and name remaining broader qualification work without implying this submission completed it.
