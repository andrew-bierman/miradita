---
title: "feat: Establish Miradita tvOS Xcode Cloud pipeline"
date: 2026-10-17T13:41-06:00
type: feat
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Establish Miradita tvOS Xcode Cloud pipeline

## Goal Capsule

**Objective:** Andrew can obtain repeatable native tvOS build and test results for Miradita without depending on this Mac's signing-profile download.

**Means:** A separate shared Cloud scheme and manual Xcode Cloud simulator workflow (KTD1–KTD3).

**Authority:** The user's Xcode Cloud permission permits establishing the pipeline. Existing setup-only limits remain authoritative. The calling LFG session implements and ships source changes, then performs account activation and reconciliation.

**Execution ownership:** Source implementation runs U1 and U4 only, returning to the caller after local verification. The caller reviews and publishes that source before executing remote U2 and final reconciliation U3. U2 and U3 are outside the source executor's completion gate; repository consent or bootstrap failure cannot prevent publishing verified prepared source.

**Stop conditions:** Stop only the affected account step if it requires a paid upgrade, new agreement, credentials, broader repository access than Miradita, unsupported security action, or an archive/delivery action. Preserve successful partial setup and report the concrete next action.

---

## Product Contract

### Summary

Add a repeatable tvOS simulator build/test lane in Xcode Cloud using the public Miradita repository. Keep the engineering app and current GitHub checks intact.

### Problem Frame

The release archive is blocked by a production Development profile download that creates no local file. Miradita currently has no Xcode Cloud product or workflow. The team already has Xcode Cloud enabled, with 25 included hours available and no usage observed during the current account check.

### Requirements

R1. Establish a Miradita tvOS Xcode Cloud workflow against the sanitized public repository with a manual start and native simulator Build and Test actions.

R2. Preserve existing Debug/Release schemes, engineering bundle identifiers, app code, capabilities, signing defaults, installed Apple TV data, and GitHub unit/Worker checks. Give Cloud configurations the registered production tvOS bundle identifier `com.biermancollective.miradita.app`.

R3. Run a self-contained existing synthetic native UI flow with actual assertions and no skipped selected tests. It must require no private URL, account, credentials, physical device, loopback fixture server, or extra provider services.

R4. Keep the initial Cloud workflow free of Archive actions and distribution postactions. No Upload, TestFlight delivery, submission, paid plan, new signing asset, new platform/capability/device, private-key handling, or additional API credential is part of this phase.

R5. Report persisted workflow settings and actual build/test outcomes separately from source preparation. Cloud simulator results cannot replace physical The Chamber acceptance, live provider E2E, export, or Apple validation.

### Scope Boundaries

Cloud signing and archive/export/validation remain follow-up work under the existing setup authorization and asset caps. This phase does not recreate the Active production Development profile. Existing engineering app/session/layout/data remain outside the work.

Considered and not built: automatic branch/PR triggers (manual bootstrap makes initial compute use deliberate); custom Cloud bootstrap scripts (the generated Xcode project is committed and there are no external app dependencies); duplicated unit/Worker infrastructure (GitHub already runs those checks); a new UI test framework (an existing synthetic native flow covers the requested lane). Revisit only when an observed Cloud failure or a separately requested recurring trigger requires it.

---

## Planning Contract

### Key Technical Decisions

KTD1. Add `CloudDebug` and `CloudRelease` configurations plus shared `MiraditaCloud` scheme instead of changing `BeszelTV`. Define their debug/release types explicitly in `project.yml`; apply the production identifier only to the tvOS app in these configurations. Both remain unsigned. Existing Debug/Release effective settings must retain their baseline values. A dedicated scheme gives Xcode Cloud product discovery a production identity while preserving engineering use.

KTD2. Associate `MiraditaCloud` with a focused `UITests/MiraditaCloud.xctestplan`. Select only `ViewModeUITests/testContentOnlyViewSettingsAndDone`, using `CloudDebug` and the existing disposable-simulator opt-in `SOURCE_FIELDS_DISPOSABLE_SIMULATOR=1` in the test runner environment. Preserve DEBUG compilation and English/U.S. locale. The test's existing launch arguments import synthetic data and exercise quiet View, Edit, Settings, demo detail, and return behavior. Do not enable the entire UI target: other suites require live servers, private state, physical devices, or separate opt-ins.

KTD3. Bootstrap through Xcode's supported Xcode Cloud UI and persist a manual workflow for the existing production ASC app and correct publisher. Choose one supported tvOS simulator destination, pin an available Xcode/macOS pair, and run Build plus the focused Test action. Ensure the shared scheme still has its target marked archivable for Apple product discovery; that scheme property does not authorize a workflow Archive action. Apple documents actions and TestFlight distribution postactions separately; remove suggested Archive/distribution defaults before creating or starting the workflow. If the supported UI cannot produce this exact build/test-only configuration, stop the account step and preserve prepared source.

KTD4. Keep account/team/profile handles and signing credentials out of committed source. Existing organization selection is an account-side configuration. Use no Cloud script that invokes the local external-SSD build wrapper: that wrapper's mounted-volume requirement is specific to this Mac. Local verification still follows that wrapper and external storage conventions.

### Assumptions

Manual-only start and one current tvOS simulator are bounded initial defaults inferred from the user's pipeline permission; automatic triggers and broader matrices are not established requirements. A focused native synthetic smoke flow is the first Cloud proof, while existing GitHub tests retain their separate coverage. Actual repository authorization and any first-product onboarding requirements are execution-time gates, not claims of completed setup.

### High-Level Technical Design

```mermaid
flowchart LR
  S[Public source and shared Cloud scheme] --> W[Manual Xcode Cloud workflow]
  W --> B[Unsigned tvOS simulator Build]
  B --> T[Focused synthetic native Test]
  T --> R[Build logs and test artifacts]
```

### Research and Existing Patterns

`project.yml` is the XcodeGen source; `BeszelTV.xcodeproj` and its shared schemes are committed. `Package.swift` and `.github/workflows/ci.yml` own existing core, formatting, Worker and unsigned native checks. `UITests/ViewModeUITests.swift` guards synthetic imports with simulator, DEBUG and explicit runner opt-in; its selected method requires no HTTP fixture. Single-pass behavior trace: the test creates `XCUIApplication`, injects synthetic layout/deployment launch arguments, enters View, opens Edit/Settings/demo through the remote, and asserts retained geometry and clean View. Missing opt-in or DEBUG causes a skip, so selected-test skip count is an acceptance gate.

Apple's [first workflow guide](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow) establishes Xcode bootstrap, product discovery, workflow actions, repository connection and 30-day artifact retention. Its [distribution workflow guide](https://developer.apple.com/documentation/xcode/creating-a-workflow-that-builds-your-app-for-distribution) distinguishes archive settings from TestFlight postactions; this plan chooses neither. Apple's [test-plan guide](https://developer.apple.com/documentation/xcode/organizing-tests-to-improve-feedback) supports explicit selected tests and environment configurations.

---

## Implementation Units

### U1. Add isolated Cloud scheme and native smoke test plan

**Goal:** Make the production tvOS product discoverable and its focused synthetic test repeatable without changing engineering behavior.

**Requirements:** R2, R3, R4. **Dependencies:** None.

**Files:** `project.yml`; `BeszelTV.xcodeproj/project.pbxproj`; `BeszelTV.xcodeproj/xcshareddata/xcschemes/MiraditaCloud.xcscheme`; `UITests/MiraditaCloud.xctestplan`; existing `UITests/ViewModeUITests.swift` as test input, not an intended behavior edit.

**Approach:** Add the configurations, scheme and test plan described in KTD1–KTD2. Regenerate the committed project with the repository's existing XcodeGen approach. Keep the original shared schemes and existing effective settings unchanged. No new application feature or test-framework code is needed.

**Execution note:** This is configuration work. Prove effective settings and the selected native test rather than adding unit tests that mirror project XML.

**Test scenarios:**

1. Existing BeszelTV Debug/Release retain engineering bundle identity, unsigned default, version, tvOS minimum and capabilities; other platform targets retain their defaults.
2. Cloud configurations resolve the production tvOS identifier; CloudDebug defines DEBUG, resolves the focused test plan, and provides the disposable opt-in to the test runner.
3. A disposable tvOS simulator executes the selected View/Edit/Settings/demo flow with zero failures and zero selected-test skips, without credentials or fixture services.
4. Regeneration preserves the intended project settings and produces no unrelated source or resource change.

**Verification:** Save an effective-settings comparison, scheme/test-plan discovery result and native test result. A passing build with all tests skipped does not complete U1.

### U2. Persist and exercise manual Xcode Cloud workflow

**Goal:** Obtain an actual service-side tvOS native build/test result for the prepared source revision.

**Requirements:** R1, R4, R5. **Dependencies:** U1 and its pushed source revision, with repository access available through existing authorized account UI.

**Owner:** Calling LFG session, after reviewed source publication; not an active unit of the source executor.

**Files:** No required source edits; private evidence under `.build/XcodeCloudSetup/`. The remote product/workflow is account state.

**Approach:** Use KTD3's supported bootstrap and exact build/test-only configuration. Limit any source-provider consent to the Miradita repository; inspect the concrete access/terms gate before proceeding. Use the included plan. Start one manual run after reading back the persisted settings. Preserve its exact source SHA, selected SDK/runtime, action statuses, logs, selected-test counts and artifact references. If authentication/onboarding or a broader consent gate prevents creation, retain the prepared source and report that gate without starting another delivery mechanism.

**Test expectation:** None added — external configuration is verified through its persisted settings and actual Cloud result.

**Verification:** Miradita product and workflow are visible with the correct repository/branch/scheme, manual start, Build/Test only and no postactions. The first run reports successful native build plus the selected test executing with zero failures/skips. An unstarted, queued or failed run is reported as that state, with its concrete blocker.

### U4. Prepare the Cloud runbook

**Goal:** Make the reviewed source ready to operate without claiming unobserved remote success.

**Requirements:** R5. **Dependencies:** U1. **Owner:** Source executor, before publication.

**Files:** `docs/release/xcode-cloud.md`.

**Approach:** Document the shared scheme, explicit test selection, manual workflow settings, artifact retention and evidence limitations. Distinguish verified source preparation from not-yet-established service setup. Link the actual source configuration and preserve existing release documentation rather than guessing remote identifiers or results.

**Test expectation:** None — documentation changes no runtime behavior.

**Verification:** The runbook allows the caller to configure U2, makes no remote-success claim and contains no private account values. Source work can return after U1 and U4 without waiting for U2.

### U3. Reconcile actual Cloud and release evidence

**Goal:** Andrew sees the real account/run outcome and remaining release gates.

**Requirements:** R5. **Dependencies:** U2's actual outcome or concrete gate. **Owner:** Calling LFG session, after remote activation attempt.

**Files:** `docs/release/xcode-cloud.md`; `docs/release/release-readiness.md` only where current evidence changes; existing GitHub release tracker and PR description updated in place.

**Approach:** Record actual source revision, workflow settings and Cloud Build/Test outcome or concrete onboarding/access blocker. Preserve local profile/export/validation and physical/live acceptance limitations. Keep private account values/logs out of public documents. Any tracked follow-up evidence edit is verified and published by the caller through the same reviewed source workflow.

**Test expectation:** None — documentation and tracker reconciliation change no runtime behavior.

**Verification:** Every success claim links to its source revision or appropriately sanitized Cloud result. No claim implies TestFlight delivery, signed archive/export, or new physical acceptance. Remove abandoned setup code or unused scripts before shipping.

---

## Verification Contract

Use existing guarded local native build tooling with external-SSD DerivedData and logs. Verify the project/scheme/test plan and run only the selected native synthetic test locally on a disposable simulator; no duplicate full core/Worker suite is needed before the changed branch's normal GitHub CI. Required source checks are original effective-setting preservation, custom Debug DEBUG compilation, explicit test environment, zero selected-test skips, focused diff review and clean project regeneration.

After publishing the source revision, remote proof is the persisted workflow settings plus one actual Cloud Build/Test run. A remote access/bootstrap gate does not invalidate verified U1 source work, but leaves U2 incomplete. Retain sanitized receipts locally because service artifacts expire after 30 days. Do not trigger an archive or signing action to compensate for a failed simulator run.

---

## Definition of Done

Source execution completes U1 and U4, then returns for review and publication; unrelated implementation and generated churn are absent. U1 requires preserved engineering defaults and a passing focused native test with zero selected skips; U4 requires the honest pre-activation runbook. After publication, the caller completes U2 only when the exact manual build/test-only workflow is persisted and its first Cloud run passes against that revision. U3 records the actual result and remaining release gates without publishing account/private data. If account consent/bootstrap prevents U2, preserve the published source and report a concrete partial result and required user action instead of claiming the pipeline is established.
