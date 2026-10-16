---
title: Homepage Beszel adapter
status: implementation pending verification
date: 2026-10-16
---

## Goal Capsule
Implement the audited Homepage Beszel systems proxy contract independently of direct Beszel. This bounded unit does not establish live Homepage acceptance.

## Product Contract
- Preserve existing customapi configurations and independent host cards.
- Typed provider selection, exact systems route and configured source identity. No imported credentials or direct-client fallback.
- Overview: systems, up. Selected ID or name: name, status, updated, cpu, memory, disk, network. Preserve explicit field order and default selection. Unknown fields and incompatible selections remain visible unsupported cards.
- Missing or malformed values remain unavailable, including zero-versus-missing distinction. Source timestamps determine freshness, never local fetch time.
- Detect incomplete pagination; do not present partial counts as complete. Response bound remains 256 KiB and at most 500 systems, as audited upstream route.

## Planning Contract
Native execution in delegated return-to-caller mode. Root owns builds, tests, independent review, device access, commits and shipping. No local network or credential access by this worker. Sources: `docs/release/homepage-beszel-parity.md`, current importer and widget contracts. No repository AGENTS file or CE configuration found. Explicit request supplies implementation authority. Plan review is root-owned; no separate completed document-review receipt claimed.

## Implementation Units
### U1. Typed adapter and import boundary
Add optional typed binding to OperationalSource with backward-compatible optional decoding. Validate route query exactly against HomepageBinding. Project nested systems response into existing statistics. Import only matching provider selections, select default/explicit fields without scalar fallback, preserve visible reasons.

### U2. Deterministic contract evidence
Add dedicated tests for overview, selected ID/name, zero and missing values, timestamps, pagination, exact endpoint restrictions, import defaults/fields/mismatch and backward-compatible customapi decoding. Root executes proof-first test before implementation and final regression set.

## Verification Contract
`swift test --filter HomepageBeszelAdapterTests`, then OperationalClientTests and deployment/configuration regression suites; root runs tests serially. Existing OperationalClientTests were inspected. Real proxy auth, physical UI, browser parity, version-specific compatibility and error recovery remain separate acceptance gates.

## Definition of Done
Scoped code and tests implemented; root records actual compile/test/review evidence before merging. No claim of live support until real configured Homepage widget is compared separately. No changes to App, project files, credentials or services.
