---
title: Miradita Brand Asset Generation - Plan
type: feat
date: 2026-10-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Miradita Brand Asset Generation - Plan

## Goal Capsule

- Objective: Miradita shows the approved canary-and-dashboard identity consistently in app launchers, Apple TV Top Shelf, and store icon artwork.
- Means: Generate the platform artwork from the approved vector master and a checked-in manifest (KTD1, KTD2).
- Authority: The approved logo and R1-R6 govern this work; Apple asset requirements govern platform packaging.
- Execution profile: Static artwork, developer tooling, catalog integration, and bounded unsigned verification.
- Completion owner: The implementing agent verifies and publishes the source change through the existing PR.
- Stop conditions: Report a missing renderer capability or rejected asset schema rather than substituting new artwork or claiming an untested platform passed.

## Product Contract

### Summary

Keep one editable Miradita logo master and regenerate all launcher and TV presentation assets from it. Replace the existing blue Perch artwork while preserving the approved canary, dashboard panels, plum background, and their proportions.

### Problem Frame

The approved logo currently exists only under ignored build output. The checked-in generator still draws an unrelated blue bird, so rerunning it would restore obsolete branding. Watch and vision targets have no configured icon catalogs.

### Requirements

**Identity and presentation**

- R1. Preserve the approved SVG artwork as the canonical editable brand source without introducing a new logo design.
- R2. Provide Apple TV app and App Store layered icons plus standard and wide Top Shelf artwork using that identity.
- R3. Replace mobile and Mac launcher artwork and prepare watch and vision icons where the installed toolchain can verify their catalog schema.

**Repeatability and evidence**

- R4. A documented generation command reproduces the checked-in catalogs from the master SVG and configuration.
- R5. Verification catches stale output, incorrect dimensions, missing catalog references, and invalid transparency before publication.
- R6. Distinguish artwork/catalog verification from physical-device acceptance and companion app release qualification.

### Key Decisions

- Approved identity: reuse the supplied vector reconstruction rather than commission a new logo because Andrew approved its appearance (session-settled: user-approved — chosen over a new logo design: the existing SVG looks right). Governs R1.

### Scope Boundaries

This work does not change app behavior, bundle identities, saved data, signing assets, Cloud history, or distribution state. It does not add promotional screenshots, invented marketing claims, launch screens, or a new in-app brand surface: these assets need separate context and are not necessary to replace existing launcher artwork. No new release archive, upload, TestFlight delivery, store submission, or device installation is part of this change.

### Success Criteria

A reviewer can compare a generated contact sheet with the approved logo, regenerate the catalogs without a diff, and inspect successful unsigned TV asset compilation.

## Planning Contract

### Key Technical Decisions

- KTD1. Preserve the approved SVG at `docs/branding/miradita-logo.svg` with its three named groups and SVG definitions intact; platform compositions select these groups rather than copy their paths into another drawing implementation. Covers R1, R4 and the approved-identity decision.
- KTD2. Add a small manifest-driven generator at `tools/generate_brand_assets.py` with configuration in `docs/branding/assets.json`. Use a project-local pinned SVG renderer and image library, recording their exact versions in `tools/requirements-branding.txt`; no global package installation or Quick Look rendering is the reproduction contract. Covers R4.
- KTD3. Use the existing `PerchTV`, `PerchMobile`, and `PerchMac` catalog identifiers to avoid an unrelated project rename. Replace their imagery and retire `docs/branding/generate-perch.swift` so there is no second active source of artwork. Covers R2-R4.
- KTD4. Use separate bird, dashboard-panel, and opaque background layers for TV and vision. Platform output extends plum to the canvas edges and lets the system apply its mask; square-to-landscape adaptation uses uniform scale and centering, never stretching the bird. Mac retains an intentionally inset rounded tile on a transparent canvas. Covers R2, R3, R5.
- KTD5. Use Apple's supported asset-catalog workflow rather than introducing an Icon Composer project in this change. Existing TV schemas and mobile/Mac size slots are the compatibility baseline; watch single-size and vision layered assets follow [Apple's app icon configuration](https://developer.apple.com/documentation/xcode/configuring-your-app-icon) and [app icon design guidance](https://developer.apple.com/design/human-interface-guidelines/app-icons). Covers R2, R3.

### Assumptions

The same approved identity should serve companion launchers. Generating their artwork does not require broadening this work into companion feature completion. Exact renderer pins and small per-platform scale/inset values are implementation details resolved against the SVG's gradients, clip paths, and fragment references.

### High-Level Technical Design

```mermaid
flowchart TB
    A[Approved SVG master] --> C[Manifest-driven generator]
    B[Platform dimensions and composition] --> C
    C --> D[Checked-in Apple asset catalogs]
    C --> E[Private visual contact sheet]
    D --> F[Regeneration and asset validation]
    D --> G[Unsigned TV compile]
```

## Implementation Units

### U1. Preserve the master and provide repeatable generation

**Goal:** Make the approved artwork the only active source for generated icons.

**Requirements:** R1, R4, R5.

**Dependencies:** None.

**Files:** `docs/branding/miradita-logo.svg`, `docs/branding/assets.json`, `tools/generate_brand_assets.py`, `tools/requirements-branding.txt`, `tools/tests/test_brand_assets.py`, `docs/branding/README.md`, `docs/branding/generate-perch.swift`.

**Approach:** Apply KTD1-KTD3. Copy the approved master from `.build/BrandingLogo/20261017/miradita-logo-reconstruction.svg` byte-for-byte before any composition work. Give the generator ordinary generate and check modes; check mode renders into ignored scratch output and reports drift without modifying catalogs. Keep temporary output on external storage using the existing storage conventions.

**Patterns to follow:** `tools/build.py`, `tools/storage_preflight.py`, and the existing `tools/tests` unittest layout.

**Test scenarios:**

1. The approved master parses and all referenced fragments resolve after layer selection.
2. Two generations with the pinned environment produce identical relative files and bytes.
3. Altering or removing a generated file makes check mode fail with its path, without rewriting it.
4. The original master remains unchanged after generation.

**Verification:** The master hash matches the approved source, the renderer handles gradients and clipping, and regeneration succeeds without a catalog diff.

### U2. Generate and integrate the platform catalogs

**Goal:** Replace the real launcher artwork and fill bounded missing companion assets.

**Requirements:** R1-R3, R5, R6.

**Dependencies:** U1.

**Files:** `App/Assets.xcassets/PerchTV.brandassets`, `App/Assets.xcassets/PerchMobile.appiconset`, `App/Assets.xcassets/PerchMac.appiconset`, `WatchApp/Assets.xcassets`, `VisionApp/Assets.xcassets`, `project.yml`, generated `Miradita.xcodeproj/project.pbxproj`, `tools/tests/test_brand_assets.py`.

**Approach:** Apply KTD3-KTD5. Populate TV app icon layers at 400x240 and 800x480, Store layers at 1280x768, Top Shelf at 1920x720 and 3840x1440, and wide Top Shelf at 2320x720 and 4640x1440. Keep mobile's existing universal 1024 square and Mac's ten existing slots. Add watch single-size 1024 and vision three-layer 1024 catalogs with platform-scoped source membership and icon names only after validating the installed Xcode schema. If a companion schema cannot be verified within this asset change, leave its target untouched and report that bounded omission under R3.

**Patterns to follow:** Existing brandassets `Contents.json`, image-stack layer ordering, appiconset manifests, and XcodeGen ownership in `project.yml`.

**Test scenarios:**

1. Every manifest image exists with the exact declared pixel dimensions and expected image mode.
2. TV and vision backgrounds are fully opaque while foreground layers contain transparent pixels and visible content.
3. Mobile's flattened icon is opaque; Mac's canvas has transparent corners outside the tile.
4. All TV icon layers share alignment at both scales and use the same order as the approved composition.
5. Each added companion icon name resolves in its target's generated build settings and catalog source membership.

**Verification:** Generated catalog checks pass, project regeneration is stable, and no target identifiers or unrelated build settings change.

### U3. Review the artwork and record bounded compile evidence

**Goal:** Show that the asset change both looks correct and packages successfully for the primary TV app.

**Requirements:** R2, R4-R6.

**Dependencies:** U1, U2.

**Files:** `docs/branding/README.md`, `tools/tests/test_brand_assets.py`, ignored `.build/BrandingAssets` review outputs.

**Approach:** Produce a contact sheet showing square, Mac, circular-mask companion, TV composite, individual TV layers, and both Top Shelf aspect ratios. Review full-size and launcher-size output for clipping, bird detail, panel alignment, color, and safe margins. Run one unsigned TV build through the guarded build entrypoint and inspect asset compiler diagnostics. Validate companion catalogs with their platform asset compiler where available; record unavailable SDKs separately without claiming runtime acceptance.

**Execution note:** This is packaging and artwork work; use asset checks and one unsigned TV compile instead of rerunning unrelated authentication or application E2E suites.

**Test expectation:** No additional app unit or UI tests; this unit changes no app behavior.

**Verification:** The reviewed contact sheet matches the approved identity, current assets regenerate cleanly, and the unsigned TV app compiles with the intended icon resources and no new asset errors.

## Verification Contract

Run the branding unittest file in the pinned project-local environment, then the generator's non-mutating check mode. Validate every generated catalog file against the manifest, inspect the contact sheet, and complete the U3 compile through `tools/build.py` with all derived data and logs on external storage. The exact developer commands belong in `docs/branding/README.md`. No credentials or private API data enter the artwork or review outputs.

## Definition of Done

The source master, manifest, generator, pinned dependencies, tests, catalogs, and usage notes are checked in together. Regeneration produces no diff; meaningful asset checks and the unsigned TV compile pass. All included companion catalogs have explicit schema verification, and any bounded companion omission is reported. The old blue-bird generator and abandoned attempts are removed. The final report links reviewable previews and clearly states the R6 evidence boundary.
