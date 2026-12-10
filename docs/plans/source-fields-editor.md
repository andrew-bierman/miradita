---
title: Native source field draft editor
issue: https://github.com/andrew-bierman/miradita/issues/4
---

## Scope and ownership
Add one native SwiftUI editor supplied with an OperationalSource and optional retained SourceDocument. Support custom-API statistics and list presentation only. Health mappings, gauge ranges, series freshness and typed Homepage Beszel semantics require their own explicit editing contract and are not guessed here. Existing configuration/store persistence remains root-owned.

## Draft isolation and stable identity
Copy source.fields into view-local State on presentation. Editing labels or units preserves key, path, kind and all existing metadata. New discovered scalar selections receive a UUID-backed key once when added to the draft, retain the exact typed path, derive only the JSON scalar kind and start with no inferred unit. Duplicate selected paths identify the existing draft field in a notice rather than creating another identity. Cancel/dismiss never invokes Save. Removing fields affects the draft only; require at least one field and validate the entire candidate source before invoking Save with the field array. Root must present a fresh editor identity when switching sources, and apply the callback to the same source configuration it presented.

## Native flow
List of existing fields opens a separate field-detail draft for label/unit edits and removal. An Add field sheet embeds SourceFieldPicker in NavigationStack, then returns selection to the outer draft. Show current response type/null/redaction/missing notices without scalar values. Existing unavailable selections remain editable/removable and are not silently deleted. Keep Save and Cancel explicit. The parent owns closing the editor after either callback.

## Verification
Root owns build and simulator/physical navigation verification. Exercise add nested scalar, edit label/unit, cancel inner edits, remove last field with blocked Save, outer Cancel preserving original, Save followed by source/card persistence and relaunch. Verify Menu/back on nested picker leaves the outer draft intact. No store writes, network, builds or device actions in the authoring unit.
