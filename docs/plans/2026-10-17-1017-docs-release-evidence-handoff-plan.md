---
title: "Release evidence and distribution handoff - Plan"
type: docs
date: 2026-10-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---
# Release evidence and distribution handoff - Plan

## Goal Capsule

**Objective:** Andrew can see which Miradita release milestones have passed and take the next concrete step toward internal TestFlight without risking the working Apple TV installation.
**Means:** Reconcile the existing release documentation with verified receipts and provide one grouped release setup checklist (KTD1, KTD2).
**Authority:** User release direction and R1–R5 govern; immutable evidence qualifies claims; no guessed publisher, account, provider or service facts.
**Execution profile:** Documentation-only change in the software repository; the implementation owner completes review, publication and checks for the new PR head.
**Stop conditions:** Stop if required receipts disagree or a proposed correction requires app identity, signing, account, device, deployment or product changes.

---

## Product Contract

### Summary

Update the release register, testing guide and README with the verified engineering and unsigned packaging evidence. Add a concrete release setup handoff and link it from the reviewer guide.

### Problem Frame

The existing testing guide still describes sanitized export, hosted CI and physical acceptance as pending. Those blanket claims conflict with completed, scoped verification. The unsigned archive also exposes an unresolved production identity decision that a cosmetic rename could mishandle. Remaining release gates need an immediate action and completion evidence, rather than another broad list of unknowns.

### Requirements

- R1. Report verified CI, coverage, unsigned archive and physical/simulator acceptance with their exact revision and scope; preserve failed intervals and earlier-binary limits.
- R2. Make internal TestFlight prerequisites actionable, beginning with owner sign-in to the existing App Store Connect session and read-only verification of the intended publisher, tvOS app record, bundle identifier, role, agreements and prior build history.
- R3. Preserve the installed bundle identity, saved session and Keychain compatibility until the intended production identity is established; no identifier or signing change is part of this work.
- R4. Keep public connected-review service, live provider fidelity and submission materials separate from internal TestFlight distribution prerequisites, with concrete missing inputs and completion evidence.
- R5. Preserve the settled product boundaries: tvOS first, quiet View with administration in Settings, and configuration-driven capabilities with faithful source accounting.

### Key Decisions

- **tvOS/TestFlight first** (session-settled: user-directed — chosen over simultaneous all-platform release: Apple TV is the main focus). Governs R2, R5.
- **Quiet View and clean Edit/Settings** (session-settled: user-directed — chosen over persistent administrative chrome: the dashboard stays on television all day). Governs R5.
- **Configuration and source fidelity** (session-settled: user-directed — chosen over hardcoded presentations and omitted upstream fields: customization must remain independent of a single backend). Governs R4, R5.

### Scope Boundaries

This pass updates existing Markdown and adds this plan only. No app code, generated project, tests, build configuration, identifier, entitlements, data, account, service or store record changes are included. No new enrollment script, release automation, evidence dashboard or duplicate runbook is needed: existing release documents already own the handoff, and their corrections remain reviewable directly.

#### Deferred to Follow-Up Work

Authenticated distribution identity/signing/export/upload, an authorized connected reviewer deployment, prerequisite-backed live provider comparisons and final store facts remain future work. iCloud stays future scope; other Apple targets remain experimental, Android unsupported and Homarr import disabled.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Keep one release register.** Extend `docs/release/release-readiness.md` and use short links from the other documents, avoiding duplicate checklists that could diverge (R1, R4).
- KTD2. **Bind evidence to immutable inputs.** Use `b73e0231014b5d70c862eadcbb670e79ee013c90` and its completed CI/archive receipts as the verified engineering baseline; later documentation commits get their own PR checks without rewriting the register for each new SHA (R1).
- KTD3. **Document the identity decision before any rename.** The local archive identifier is `local.miradita.BeszelTV`; the display name is Miradita. Record production identity as unknown until authenticated compatibility checks complete, and do not invent a replacement identifier (R2, R3).
- KTD4. **Verify documentation directly.** Use receipt comparison, Markdown link checks, focused contradiction review and whitespace validation; unit/native tests would add no proof of these textual corrections (R1–R5).

### High-Level Technical Design

The checklist presents parallel release lanes rather than one combined prerequisite list.

```mermaid
flowchart TB
  A[Verified engineering and unsigned packaging] --> B[Owner signs in to App Store Connect]
  B --> C[Read-only publisher and app identity compatibility]
  C --> D[Authorized signed distribution and internal TestFlight]
  A --> E[Authorized public reviewer service inputs]
  A --> F[Prerequisite-backed live provider comparisons]
  D --> G[Final submission facts and accepted review access]
  E --> G
  F --> G
```

### Assumptions

The smallest useful finish for this run is an accurate release handoff while external publisher and service facts remain unavailable. This is an agent-selected scope, not a claim that the broader launch request is complete. Existing account sign-in must be performed by the account owner; this pass neither requests credentials nor attempts authentication.

### Sources

- `docs/release/release-readiness.md`, `docs/release/reviewer-guide.md`, `docs/testing.md`, `README.md`, and `project.yml` establish current documentation ownership and local identity.
- `.build/SpacingRemediation/shipping-final/watch-result.json` records the completed b73e023 hosted verification and its denominators.
- `.build/ReleasePackaging/b73e023-unsigned/packaging-receipt.json` records exact-source unsigned packaging and archive metadata.
- `.build/SpacingRemediation/release-account-audit/asc-session-check.json` records the existing sign-in gate, without establishing any authenticated app record or permissions.
- `docs/solutions/tvos-native-modal-visibility.md` requires separate functional and rendered acceptance; `docs/solutions/homepage-import-evidence.md` distinguishes source evidence from live provider parity.

Ignored receipts are local evidence for implementation, not new public links or artifacts to publish. Public documents should retain enough nonprivate revision, run and result metadata to stand alone.

---

## Implementation Units

### U1. Reconcile verified engineering and packaging evidence

**Goal:** Remove contradictory pending claims while retaining the limits of every accepted interval.
**Requirements:** R1, R3, R5.
**Dependencies:** None.
**Files:** `README.md`, `docs/testing.md`, `docs/release/release-readiness.md`.
**Approach:**
1. Anchor the verified engineering interval to b73e023 and run 39047436552: 476 XCTest cases, 473 passes, three expected skips, zero failures; seven formatter passes; required Swift HTTP test once in 2.108 seconds; Worker and unsigned Release compile checks passed.
2. Record Core coverage as 5,918/6,139 lines and 3,514/3,888 regions; MetricFormatting as 43/44 lines and 22/23 regions. Keep SwiftUI views excluded and no branch percentage with a zero denominator.
3. Add unsigned archive evidence: exact source, binary SHA256, tvOS arm64/minimum17/SDK26.5, Miradita display name, local identifier, version1.0.0/build1, valid metadata/privacy plist and compiled icons. Signature/profile absence is intentional; this is neither distributable nor store validated.
4. Keep the updated physical live/Demo results distinct from clean simulator evidence and the older 15-minute soak/layout-copy binary. Preserve historical failures and source-equivalence qualifications; link detailed register entries rather than repeat the full history in README/testing.
**Patterns to follow:** Existing register evidence table and explicit acceptance boundaries; KTD1–KTD4.
**Test expectation:** none — no executable behavior changes.
**Verification:** Every changed numerical or status claim matches its named receipt; no blanket pending-CI/export/physical assertion survives outside an explicitly historical context. The normal Release archive is never described as signed, uploaded or accepted by App Store Connect.

### U2. Provide one actionable release setup handoff

**Goal:** Give Andrew a short, ordered next-action checklist with observable completion evidence.
**Requirements:** R2–R5.
**Dependencies:** U1.
**Files:** `docs/release/release-readiness.md`, `docs/release/reviewer-guide.md`.
**Approach:**
1. Add a stable release setup section grouping internal TestFlight account/identity/signing, connected reviewer service, live provider qualification and submission material. Each group distinguishes verified facts, unknown inputs, next actor/action and completion evidence.
2. State the immediate owner action once: sign in to the existing App Store Connect session. Then read-only inspect intended team/app/platform/bundle ID/role/agreements/prior builds before making identity or signing decisions. Xcode Admin access does not establish these facts; account failure does not establish that no app exists.
3. Specify subsequent distribution work as gated future actions: compatibility decision, authorized signing/export and final build identity, validation/upload and processed internal beta. Keep all publisher/record creation, agreement acceptance and uploads outside this docs pass.
4. Preserve the existing public service authorization inputs: target/hostname, lifecycle and availability owner, cost/abuse bounds and logging/retention facts. Keep exact upstream widget/version/authorized-reference and timestamped comparison prerequisites separate; do not repeat failing calls without those inputs.
5. Keep the reviewer guide focused on the account-free route, clear ready/not-ready boundaries and a link to the grouped release setup section. Move duplicate historical timing/driver prose out of that walkthrough, preserving its evidence in the release register. Replace any implication that public provisioning is actively underway with its actual unprovisioned/unaccepted state; retain the established Demo labels and steps.
**Patterns to follow:** Existing gate table, reviewer connected-access disclaimer and KTD1–KTD3.
**Test expectation:** none — this is a documentation handoff, not new product flow.
**Verification:** A reader can identify the one immediate owner action and each later completion criterion; the checklist cannot imply that public reviewer hosting is automatically required for an internal beta. No proposed identity, provider parity, hosting target, legal/support fact or distribution permission is presented as approved or verified.

---

## Verification Contract

Read the exact existing receipts before editing. Compare the resulting four-document diff with U1/U2 and validate local Markdown targets and stable section anchors. Run `git diff --check` and a focused stale-status/contradiction scan; preserve legitimate pending distribution/provider/reviewer gates. Inspect the public diff for private endpoints, credentials, account/team identity and raw device data.

No local unit, native, device, account, build or deployment actions are needed. Existing CI runs on every pull request, so publishing this docs-only commit still requires its own current-head hosted result through the normal single-owner watcher. Do not duplicate the already completed b73e023 watch or change the workflow to avoid checks.

---

## Definition of Done

U1 and U2 are implemented in the named documents and their local links/anchors work. Claims are accurate to the evidence and historical scopes remain intact. The diff contains no production or abandoned experimental changes, secrets or invented release facts. Review findings are resolved or durably recorded, and the new PR head reaches CI-decided through the existing shipping process. The handoff explicitly leaves distribution and submission incomplete until their separate gates pass.
