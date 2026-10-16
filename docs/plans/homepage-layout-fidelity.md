# Homepage layout fidelity — bounded ancestry slice

## Plan and audit

Use the existing Homepage importer and native configuration; preserve current personal configuration and source array order. Root owns shared-file integration, builds, tests and physical acceptance. This is a CE plan/work return-to-caller unit; there is no commit or runtime verification in this lane.

Current services-response import preserves service/widget encounter order and depth-first group order but drops nested ancestry from native section identity/display. It ignores empty group presentation. It always adds independent Computers first, uses two native columns and standard density, takes widget family from explicit source configuration, and does not apply service weight, display, style, refreshInterval or links. The actual configured customapi and Beszel field shapes remain governed by existing provider contracts. `/api/services` is not evidence of settings.yaml columns, tabs, bookmarks or info widgets. Do not guess those values or reorder by weight.

Implement only a bounded breadcrumb label and typed source location on sections. Top-level labels, bindings, card identifiers and order stay unchanged. Native sections remain flat. Empty groups and unsupported layout metadata remain visible in persisted import evidence/report rather than fabricated cards. A breadcrumb longer than 120 characters falls back to the intact leaf name with an explicit report reason. The path, not a capped string, retains identity within the imported source snapshot.

## Ownership and integration

Worker owns `Sources/DashboardCore/HomepageLayoutProjection.swift`, `Tests/DashboardCoreTests/HomepageLayoutProjectionTests.swift`, and this note. Root owns `DashboardConfiguration.swift`, `OperationalClient.swift`, `BoardImportReport.swift` and integration with the evidence persistence slice.

1. Add optional `sourcePath: SourceFieldPath?` to `DashboardConfiguration.Section`, default nil in its initializer. Synthesized Codable preserves old layouts. SourceFieldPath already validates on construction and decoding, is immutable, and bounds components/indices. Do not require evidence for ordinary native configurations. A positional path is an import-snapshot reference, never a live binding; validate its resolution when inspecting associated evidence, showing unavailable when absent.
2. In importer `visit`, add default `ancestorNames: [String] = []` and `ancestorIndices: [Int] = []`; enumerate groups. After validating groupName/services, derive `names = ancestorNames + [groupName]`, `indices = ancestorIndices + [groupIndex]`. Only for groups that emit cards call `HomepageLayoutProjection.group(names:indices:)`, use its title and sourcePath in Section. Pass arrays into nested visit. Keep groupOrdinal IDs and current card sequence. Do not validate empty group labels more strictly as a side effect.
3. In report recursion, carry ancestorNames/indices similarly. For groups with a candidate section, use the helper to report nested label translation and optional titleNotice. Report should explicitly say native sections are flat and exact ancestry is recorded in section sourcePath plus the original document. Preserve empty group reason. Existing metadata entries must continue to state that columns/style/weight/display are not applied; do not advertise their support.
4. Root should add report regression for long ancestry fallback and absence of claims about columns/density application. The helper tests are intentionally written before implementation/integration; no test run occurred in this lane.

## Verification gate

Run HomepageLayoutProjectionTests, BoardImportReportTests, existing import conservation/configuration tests and evidence-persistence regressions serially in root's lane. Inspect nested same-leaf groups and long breadcrumb report in isolated simulator. Existing flat configured boards must preserve labels/order/cards exactly. Verify exported/reloaded native configuration retains typed source paths, while legacy layouts without them still decode. No live endpoint or credential access required for this change; no claim of lossless Homepage layout support.
