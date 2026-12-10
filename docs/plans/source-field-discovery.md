---
title: Discover typed source fields for persisted selectors
issue: https://github.com/andrew-bierman/miradita/issues/4
---

## Goal
Expose every retained JSON node as backend-neutral field metadata, so a native editor can distinguish selectable scalar values, containers, nulls, redactions and unavailable data. This unit supplies the catalog and safe persisted path contract, not the editor or an automatic provider.

## Decisions
Use typed key/index path components; neither dotted strings nor inferred numeric keys are safe identities. Serialize the components explicitly. Preserve encounter order and all array positions. Array paths identify positions, not enduring entities: the editor must warn about arrays that reorder. Duplicate object keys have no unambiguous persisted selector; preserve their descriptors and children with an explicit ambiguous status instead of choosing a value. No field values enter the metadata catalog. Units come only from explicit adapter metadata, never names or magnitude. Existing SourceDocument bounds remain authoritative; invalid persisted paths reject rather than truncate.

## Units and integration
U1: SourceFieldPath Codable/Hashable value plus exact resolution against the redacted document. Missing paths remain distinguishable from an explicit JSON null. Resolve duplicate keys as ambiguous, not first-match.
U2: SourceFieldCatalog recursive descriptors with path, type, availability, supplied unit and children. Root scalars and empty containers remain represented.
U3: Regression coverage for punctuation/empty/numeric keys, nested arrays, null/redacted distinction, duplicate keys, explicit units, persistence round trips, invalid negative/deep paths and source changes.
Root later adds optional path to OperationalField while retaining legacy key identity, routes customapi projection through typed resolution, and wires native editor selection/persistence. Those are separate integration gates; this catalog alone does not complete dynamic configuration.

## Verification
Tests authored before implementation; root owns red/green execution, integration review and app/device builds. No network, credentials, device activity or existing-file edits in this unit. Review requires metadata to omit raw values, selected paths to survive object reordering and source-shape drift to fail explicitly.

## Planning confidence and boundaries
Design is bounded by the existing retained document and requested field selectors. No new framework, provider inference or schema persistence. Root owns canonical changes and independent review. Array positional instability and duplicate-key ambiguity are explicit, rather than silently guessed.
