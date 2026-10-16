---
title: Preserve provider response data in native details
issue: https://github.com/andrew-bierman/miradita/issues/4
---

## Goal and scope
Configured summaries currently omit source-provided fields. Retain a separate transient typed source document, then expose a native hierarchical inspector from widget Details. Keep selected summaries unchanged. No credentials, network access, configuration migrations or persistence are introduced.

## Implementation
U1: Add SourceDocument with JSON null, boolean, exact numeric token, string, object fields and ordered array elements. Validate JSON, enforce existing 256 KiB payload boundary plus explicit structural bounds; an exceeded bound produces a visible whole-document unavailable reason, never a partial tree falsely presented as complete. Redact credential-key values before retaining them, with a visible reason. This is defensive redaction, not a universal secret detector.
U2: Add optional document to WidgetSnapshot; failed refresh preserves last-good document. Successful refresh must receive a replacement rather than attach old data to a new timestamp. Root integrates fetch and configured projections outside this unit.
U3: Native tvOS Details links to Source data; containers navigate to child lists and leaves retain their JSON type and value. Arrays keep original order. Object fields keep response encounter order. No backend-specific UI or WebView.

## Verification contract
Write tests first for unknown nested content, null/false/zero, precise numeric tokens, redaction, malformed/oversized/deep inputs, and failed-refresh retention. Root owns red/green test execution, app build, independent review and remote navigation. Inspect every reconstructed snapshot for document propagation. UI validation must include a nested synthetic response and stale retained data; current real response census contains only flat fields.

## Risks and boundaries
Explicit 32-container depth and 10,000-node bounds protect native navigation; no claim of lossless support beyond bounds. Raw payload must never be logged or persisted. Source strings can contain sensitive content without a recognizable key; display is local, and no screenshots of arbitrary real source documents are authorized by this implementation. API hookup and physical evidence remain external integration gates.

## Planning review
Bounded return-to-caller implementation; settled product direction unchanged. Confidence: high for model/UI unit, pending root integration and runtime verification. Non-interactive design review checks freshness attribution, ordered arrays, exact numeric values, secret-key retention, explicit incompleteness and navigation depth. No architecture expansion required.

## Integration checkpoint and follow-on acceptance

Root attached documents in OperationalSnapshots and the independent HomepageBeszelAdapter, retained them in ObservedTimeSeries and configured card projections, and preserved provider unsupported explanations. Full package verification: 238 XCTest cases, 3 skips, zero failures; 7 formatter tests pass. Release UI verification is pending.

User architecture clarification: retention is not complete merely because an inspector exists. Next planned unit is a provider-owned typed field/capability catalog (stable paths, types, units, availability/provenance and safe unknowns), consumed by configuration editors and persisted presentation selection. Keep compact defaults separate from data availability. Audit direct Beszel separately from Homepage Beszel. Source payload bounds, pagination and history range limits need visible completeness metadata. Board metadata/layout and nested projection require separate tests; do not represent current scalar projection as universal support. Independent review must inspect all projection/reconstruction boundaries for unintended trimming and secret exposure.

## Independent integration review (2026-10-16)

Source-only reviewer confirmed document propagation through the named integration paths. Credential-named fields could still be projected into summaries: resolved by sharing the redaction-key policy with scalar projection and adding a regression; 26 focused tests pass after this fix.

Open recovery finding: OperationalStore retains last-good data for thrown transport failures, but replaces it for HTTP-200 domain authentication/unavailable/unsupported results. Before changing this, represent the latest response/error envelope separately from the last successful measurement so neither is silently discarded or assigned the other's timestamp. Add success → HTTP-200 domain error → recovery store tests, including source identity changes. Current inspector follows the current snapshot; do not claim all domain failures preserve last-good data.

Runtime status: Release simulator test build succeeded before the final credential-key guard. No physical deployment or source-inspector remote navigation has been verified for this change. Existing physical session is preserved.

### Recovery finding resolved in source and deterministic tests

Added typed FailureValuePolicy: adapters preserve their own degraded values by default; customapi and Homepage Beszel explicitly opt into last-successful retention. This avoids overwriting activity adapters' intentionally unknown counts. OperationalStore caches successful samples by complete source configuration and invalidates edits/removal/reset. WidgetFailedResponse retains the last received failed response separately, with request time and unsupported reason; card/detail label retained measurements “Last known sample.” A later transport failure does not mislabel the earlier received envelope as the latest request's response.

Verification: full suite 241 tests, 3 skips, zero failures plus 7 formatter tests. Subsequently added series-domain regression: all 3 OperationalDomainFailureTests pass. Final signed-ad-hoc Release simulator build-for-testing succeeds (`.build/AuthProfile/retention-release-build-v2.log`). Source inspector physical/navigation acceptance remains pending; no new TV deployment.
