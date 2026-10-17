# Release readiness — preparation draft

Miradita is a native SwiftUI and Swift Charts dashboard, focused on Apple TV.
TestFlight comes first, with App Store preparation in parallel.
**This is not an accepted release or submission-ready checklist.**
This register binds the earlier exported engineering checks and unsigned packaging to `b73e0231014b5d70c862eadcbb670e79ee013c90`. The later top-padding correction has separate simulator and physical evidence at private source `bf9925d`; it requires its own exported-head checks. Other intervals retain their source/binary boundaries below, including the earlier `a753564` baseline. Follow [PR #23](https://github.com/andrew-bierman/miradita/pull/23) for the latest head and [the release tracker](https://github.com/andrew-bierman/miradita/issues/19) for outstanding acceptance.

## Implemented scope

- Quiet View; explicit Edit; connections and administrative actions in Settings.
- Configuration-driven cards, details, layouts and capability policy.
- Native card add/edit/duplicate/remove, sizing, ordering and compatible source choices.
- Section creation, naming, ordering and removal with explicit card retention.
- Dashboard title independent of the saved-layout name; device-local saved layouts.
- Appearance, density, columns, paging and computer metric controls.
- Per-card visible values, order and labels for statistics, lists, health, gauges and time series.
- Draft Done/Cancel boundaries, guarded target-layout saves and source-reimport preservation.
- Independent direct Beszel sessions and Homepage source connections.
- Origin-scoped Basic or bearer source credentials, with device-local Remember/Forget.
- Retained bounded import inventory, separate from the active layout's 32-card limit.
- Clearly labeled healthy demo; unavailable, unsupported, zero and missing values remain distinct.

Release capabilities enable Homepage, Beszel and the healthy demo.
Homarr import, developer scenarios and structured agent-activity adapters are disabled.
Provider definitions, filters, source paths and gauge ranges outside native controls remain Advanced configuration.
Configured sources are required; the native Source picker does not discover arbitrary integrations.
See [setup](../setup.md), [architecture](../architecture.md) and [testing](../testing.md).

## Verification register

| Evidence | Actual result and boundary |
| --- | --- |
| Review-fix Core checks | 56 targeted tests passed at the review-fix input set committed in `3b71466`. The later full hosted package run below validates production including the subsequent recovery-route text changes. The focused post-CI import/resolver repair also passed 40/40 with no skips. |
| Exported hosted checks `b73e023` | [Run 39047436552 passed](https://github.com/andrew-bierman/miradita/actions/runs/39047436552): 476 XCTest cases, 473 passes, 3 expected skips, 0 failures; plus 7 formatter passes. Worker contracts/bundle/runtime, the named production Swift HTTP test exactly once (2.108s), coverage collection and unsigned tvOS Release compilation passed. Xcode 26.5 (17F42) / tvOS 26.5 SDK was verified; runtime deployment remains tvOS 17. This qualifies the named engineering baseline, not subsequent PR heads. |
| Later documentation-only head `388bac9` | [Run 39049929388 passed](https://github.com/andrew-bierman/miradita/actions/runs/39049929388): 476 XCTest cases, 473 passes, 3 expected skips, 0 failures; plus 7 formatter passes. Worker handler/bundle/runtime, coverage and unsigned tvOS Release build passed; the required Swift HTTP test passed exactly once in 2.023s. Core and MetricFormatting coverage denominators and percentages match the `b73e023` figures below. This is the latest accepted prior CI interval; it excludes the top-padding correction. |
| Earlier normal Release unsigned archive `b73e023` | Packaging passed from exact source with all 133 production files (83 Swift files and 50 resources). The archive targets arm64 AppleTVOS, minimum tvOS 17.0 / SDK 26.5; display name Miradita, local identifier `local.miradita.BeszelTV`, version 1.0.0/build 1. Archive/app/privacy plists are valid; compiled icon assets include the app and App Store icons. Signing identity, team, signature and embedded profile are intentionally absent. This archive excludes the later top-padding change. It is not distributable or App Store validated and was not installed or exercised by this packaging check. |
| Earlier hosted checks `0514117` | [Run 39036298514 passed](https://github.com/andrew-bierman/miradita/actions/runs/39036298514): 476 XCTest cases, 473 passes, 3 expected skips, 0 failures; plus 7 formatter passes. Worker contracts/bundle/runtime, the named production Swift HTTP test exactly once (1.858s), coverage collection and unsigned tvOS Release compilation passed. Xcode 26.5 (17F42) / tvOS 26.5 SDK is explicitly verified; runtime deployment remains tvOS 17. |
| Earlier local export `839c523` | 464 XCTest cases: 461 passed, 3 expected skips; plus 7 formatter tests passed. Earlier revision only. |
| Earlier local API/compile checks | Named production Swift-to-local-Worker HTTP test passed once; locked Node handler, bundle and actual runtime checks and unsigned tvOS Simulator Release compilation passed at the earlier export. |
| Public `3b71466` native interval | 9 cases: 4 passed, 5 driver/assertion failures. The interval is not accepted as a passing full suite. |
| `e8a4df3` targeted native interval | All five cases passed with no skips: second-generation reimport, gallery drilldown, complete ordinary Demo preservation, source/privacy navigation and configured-source identity/authorization. The ordinary Demo case covered all 12 cards and two computers’ 15 metric groups. |
| Bounded rendered review | 28 originals from `3b71466` and 58 from `e8a4df3` reviewed individually. Actual images exposed Settings compression and a scrolled host-title overlap despite functional passes. Fresh originals at `573a8c0` confirm both fixes; the complete affected flow passed at `46cf377` with the same app binary. |
| Earlier mixed-row horizontal correction | A full-width Original row expanded the shared leading stack while the height-capped sized row stayed narrow: mixed-row margins were 144/1,044 points. One native flexible-width frame centers the grid horizontally at 594/594 without changing card units, columns or within-grid placement. The regression passed in 44.412s after its 44.319s RED; size/move/chart persistence passed in 158.185s. Loading/offline/recovery passed in 38.546s after two retained runner opt-in/script skips. All 18 paired light simulator originals were reviewed; this is not dark or physical rendering acceptance. |
| Top-padding correction `bf9925d` | On the tested TV viewport, native layout already supplies 60 points of top clearance; the root content added another 64. Removing only that extra top padding preserves native top anchoring, horizontal/bottom padding and non-tvOS behavior. The safe-top/complete-focused-overflow/relaunch regression passed in 73.883s after its 74.010s RED. Flow/loading/recovery passed in 38.643s, size/move/chart persistence in 158.115s and horizontal margins in 44.490s: four simulator cases, zero failures or skips. A rejected vertical-centering experiment failed in 10.899s with a 37.5-point shift and a clipped final card; it is excluded from the accepted fix. Nine vertical and four flow originals, plus the physical before/after pair, received independent rendered review. |
| Top-padding normal Release physical flow | Source `bf9925d` built, passed signature verification and installed in place. Executable SHA256: `5633943d2e123bd21de776bc1b4cd3a19ad6dcdb20870e9471a804c2a0410268`. Restored session, two real hosts with 60 history samples each, refresh, View/Edit/Settings, Home/reentry and terminate/relaunch passed in 131.554s, zero failures or skips. A separate 4.032s capture passed; the physical before/after pair shows top clearance changing from 124 to 60 points. The board overflows, with the next row partly visible; this is no whole-board centering proof. No credentials were submitted or configuration reset. One known-app activation succeeded afterward; View was observed inside the capture, not independently after activation. Full Demo, soak, password entry and default-idle behavior were not rerun on this binary. |
| Final affected native flow `46cf377` | Passed in 94.357 seconds, no skips: focused Settings gear, ordinary Demo host details, CPU/Memory/System scrolling, Back to Settings, privacy path, header Done, Edit Done, clean View and original card geometry within one point. |
| Fresh protected-source native flow `a753564` | Passed in 770.050 seconds: 1 pass, 0 failures, 0 skips. Production clients called a synthetic localhost Worker through wrong/correct Basic auth, Cancel, Remember off/on, relaunch, protected import, field save/restore, Forget, bearer preview and final Forget with anonymous state and zero saved credential references. The previous `f2d06f0` runner abort occurred before credential entry; exact-label predicates fix its 129-character query without shortening assertions or waits. |
| Settled editor gallery `a753564` | Existing-binary read-only light/dark navigation passed in 324.505s, no skips. All 13 originals were reviewed individually. The light card-fields screen is opaque/readable; the earlier dark queue frame captured during navigation remains excluded from visual acceptance. This is not proof of that exact dark queue state or a physical result. |
| Earlier physical baseline build and installation | All 133 production files match the normal Release baseline byte-for-byte and by mode. It built, passed signature verification and installed preserving app data. The restored-session and soak tests below made no credential, source-configuration or layout writes. |
| Earlier physical revision `9507c05` | Its planned 15-minute soak failed after 414.909 seconds. It is not the current candidate and is not post-fix soak acceptance. |
| Earlier current-baseline physical failures | The initial host wait failed after 32.181s; a later bounded diagnostic failed after 91.931s at an accessibility-hierarchy timeout. An idle main thread and foreground-inactive scene were observed. The bounded Home-icon diagnostic had 0 passes, 0 failures and 1 skip. No authentication, Keychain or screen-saver root cause is proven. |
| Normal Release restored-session baseline | Passed in 132.491s: two real, nonfixture hosts with 60 history samples each; navigation/focus, three Settings refreshes, 35 seconds of vertical geometry observation with zero measured shift, Home/reentry and terminate/relaunch restoration. Automatic screen saver and sleep were disabled. |
| Normal Release physical soak baseline | Passed in 905.726s, 0 failures and 0 skips. The completed soak covered 904 seconds and 171 observations, with 15 sample changes per host and zero measured frame shift. Automatic screen saver and sleep were disabled; this qualifies that condition only. |
| Earlier horizontal-padding candidate physical live flow | That normal Release built, passed signature verification and matched all 133 reviewed production files (83 Swift files and 50 resources). Its restored-session/history/navigation/refresh/Home/relaunch flow passed in 131.418s, 0 failures and 0 skips, preserving the session. It predates the top-padding correction; earlier soak/copy results remain tied to their earlier binary. |
| Retained Demo driver failures | The first physical driver failed at Workers after three details in 390.380s; a reviewed geometry driver reached eight details and failed at Network in 232.448s. Both teardowns restored the original clean live View. A separate normal Release simulator diagnostic failed in 108.219s and exposed a right-column navigation cycle while Network occupied the left column. These are retained failures, not production focus or authentication diagnoses. |
| Corrected normal Release Demo traversal | Aligning the test driver with the target column before vertical movement passed all 12 simulator routes in 109.628s. The physical walkthrough then passed in 218.531s, 0 failures and 0 skips, on the unchanged updated app: all 12 details across six families, both 30-sample host histories, Demo provenance, Back-to-Settings focus, original active layout ID and saved-layout ID set, original host IDs and final clean View. Actual remote focus remained required before Select; no assertion was weakened. This does not prove every chart point, every metric group or complete serialized configuration equality. |
| Post-run device handoff | Final View and identity checks were observed inside XCTest and the private capture. A later process query found no matching app process; one activation of the known installed app succeeded without reset, replacement or configuration changes. The activation response confirms the request, not a subsequent rendered View observation or a proven termination cause. |
| Clean account-free normal Release simulator | Ordinary entry, host and operational Demo details, Back to Settings and return to the dashboard passed in 83.910s, 0 failures and 0 skips. A newly created task-owned simulator received the normal Release with no injected app arguments, environment, configuration or credentials; Settings showed Not connected and no Disconnect control before and after Demo. All seven settled originals were reviewed individually by the native owner, caller and independent visual reviewer, with no blocking overlap or truncation in the captured viewports. The Demo entry image is scrolled to the focused hosts; returned Settings leaves the connection summary above the viewport. Secondary queue headings are dim; no measured contrast-compliance claim is made. This is a two-detail account-free route, not full physical Demo or connected-feature acceptance. |
| Earlier physical baseline disposable saved-layout copy | Passed in 227.993s, 0 failures and 0 skips, on the earlier installed normal Release baseline used for the 905.726s soak. Duplication, copy selection after relaunch, restoration of the original active layout ID, deletion of only the validated copy, original selection after relaunch and return to clean View passed. The initial saved-layout ID set was restored; the original session and source configuration were unedited. This checks identity, selection and copy lifecycle; it does not establish complete serialized layout/source equality or editing every field. |

Debug native fixture checks use Release capabilities on a tvOS 26.5 Simulator.
They are distinct from the separately identified normal Release simulator runs, real upstream data and physical-device acceptance.
Static image review does not prove animation, spoken VoiceOver, all-day operation or complete E2E behavior.
Coverage figures must retain their exact production target, denominator, revision and interval; no universal coverage claim is made.
At `b73e023`, DashboardCore covered 5,918/6,139 lines (96.4001%) and 3,514/3,888 regions (90.3807%); MetricFormatting covered 43/44 lines (97.7273%) and 22/23 regions (95.6522%). These package figures exclude SwiftUI App views. The compiler reports a zero branch denominator, so no branch percentage is claimed. The three package skips are the unsigned Security round trip and opt-in live Homepage/external Kitchen Sink checks.

The 83.910s entry and 109.628s full traversal used earlier clean-test source variants. The exported `CleanReleaseDemoUITests.swift` retains the reviewed column-first driver and removes diagnostic-only code; acceptance of that final file relies on [source-equivalence review](https://github.com/andrew-bierman/miradita/issues/10#issuecomment-6235155385), with no later exact-file native rerun.

The earlier unsigned archive executable SHA256 is `21ddd585942f2b62a76a412b677aeb044a388d192226a24fb5f24770234fcd0c`. It identifies that packaging artifact; it excludes the top-padding change and does not identify either separately installed physical test binary. Legacy product/scheme names remain implementation identifiers, and production bundle compatibility is unresolved.

## Engineering and release gates

| Gate | Required completion |
| --- | --- |
| Native verification boundary | The fresh protected-source journey passed on `a753564` without skips or assertion weakening. Simulator evidence does not establish physical remote typing, real account acceptance or all-day stability. |
| Visible polish | Gear, host-title and mixed-row horizontal spacing corrections have bounded rendered acceptance. The later top-only correction passed four simulator cases and physical live/capture checks; it preserves native top anchoring and scrollable overflow. See the [padding follow-up](https://github.com/andrew-bierman/miradita/issues/11#issuecomment-6234970734). Broader native-polish/accessibility limits remain open. |
| Exported verification | Hosted verification passed through prior documentation head `388bac9`. Require separate exported-head checks for the later top-padding correction; the PR carries that result. Earlier CI/native figures do not substitute for it. |
| Physical acceptance | The top-padding binary passed its restored-session/remote flow and capture. The full physical Demo, account-free simulator route, 15-minute soak and disposable copy belong to earlier source/binary intervals and were not repeated for this correction. Earlier failures remain recorded. Default-settings idle suppression, resource leaks, genuine OS network/wake, spoken VoiceOver and all-day operation remain unqualified. |
| Live Homepage fidelity | Complete scoped source-to-native accounting and deployed settings/layout/provider comparisons; retained inventory and direct Beszel success do not prove universal Homepage parity. |
| Homepage-to-Beszel route | A working server-side widget with an already authorized credential reference, installed versions and exact widget/field configuration; compare browser, proxy and native values at matched sample times independently of direct Beszel. No secret retrieval is needed. |
| Upstream source prerequisites | Resolve the queue adapter's authorization-required response; obtain valid memory measurements and their measurement timestamps from the affected resource source. Missing/null values cannot establish parity or become zero/demo values. |
| Reviewer access | Provide a trusted-HTTPS synthetic service on ordinary internet. The clean account-free normal Release simulator entry/return route and full signed-in physical Demo walkthrough passed separately. Local implementation is not public reachability. |
| Distribution | Publisher, connected account permissions and active Free/Paid agreement statuses are verified below. Exact app-record/registered-identifier compatibility and signing/profile metadata remain unchecked. The unsigned archive at `b73e023` excludes the top-padding change. Require authorized distribution provisioning, signed archive/export and final build identity; account labels and development signing do not establish upload readiness. |
| Submission material | Final support/privacy destinations, review contact, service logging/retention facts, truthful assets and required store declarations. These facts remain unknown or unverified, not presumed absent. |

The local Worker exercises production clients with synthetic API calls.
Its public routes remain disabled; no publicly deployed or accepted reviewer service is claimed.
Provisioning still needs a concrete authorized target, hostname, cost/abuse bounds, availability owner and lifecycle.
Do not publish a personal service or depend on a private network to fill this gap.
Any dedicated reviewer credentials belong only in App Store Connect review fields.

The configured CI workflow uses Node 24, locked Worker dependencies, handler/bundle/runtime checks,
one instrumented package run requiring the named Swift HTTP test to pass, and an unsigned tvOS Release build.
The linked hosted run is a passing result for its exact head; later heads need their own checks.
Unsigned compilation does not establish signed session storage, native interaction or distribution readiness.

## Release setup

**Current setup gate:** Publisher confirmation and App Store Connect access are complete. The remaining read-only identifier/signing audit is paused for browser coordination: a Cloudflare authorization tab was visible, but one passive check established neither pending consent nor completed authorization. Resume the exact metadata checks below once the shared browser is released; no credential sharing or repeated authorization polling is needed.

### Internal TestFlight

**Verified:** Andrew confirmed **Bierman Collective LLC** as publisher. The connected App Store Connect profile displayed Account Holder and Admin, All Apps access, Create Apps, Certificates, Identifiers & Profiles and cloud-managed distribution-certificate access. Free Apps Agreement and Paid Apps Agreement were Active. No agreement or account setting was changed. These observations establish the displayed access, not a usable signing identity/profile, archive validation, successful upload or processed beta. The earlier `b73e023` engineering checks and unsigned packaging retain their separate scope above.

**Next read-only checks:** Searches for app names Miradita and Beszel in the current organization's all-types/all-statuses catalog returned no matches. This does not establish that an identifier is unregistered or that no differently named app record exists. Check the registered identifiers for those names, `local.miradita.BeszelTV` and the exact provisional candidate below, then inspect any relevant platform/capabilities, app-record compatibility and prior build/version sequence. Inspect relevant certificate type/status/expiry and tvOS development/App Store profile metadata without creating or downloading assets. The local version 1.0.0/build 1 is not yet an approved upload sequence.

At that earlier archive revision, the app displayed **Miradita** but used `local.miradita.BeszelTV`; product/scheme names still retained BeszelTV. Current product/scheme names use Miradita; [engineering bundle compatibility](product-identity.md) retains the existing installation identities. The provisional candidate **`com.biermancollective.miradita.app`** follows a bounded observed publisher namespace convention. Its exact registration, availability and signing compatibility remain unchecked; it is unapproved for registration. Preserve the installed identifier, saved data and Keychain access until app-record and entitlement/access-group compatibility are established. If a different identifier is required, present the install/session consequences before changing it.

**Completion evidence:** The verified publisher/app/platform/identifier and permissions, an explicit compatibility decision, then an authorized distribution-signed archive/export with exact source/version/build/signing provenance, successful validation/upload and a processed internal TestFlight build. Unsigned packaging alone completes none of those distribution steps.

Read-only inspection can resume after browser coordination. App-record/identifier creation or changes, security/signing mutations and upload remain outside the current authorization; bring one concrete setup proposal back after the metadata checks. Public connected-review hosting is a separate lane and is not automatically an internal-beta prerequisite.

### Connected reviewer service

**Verified:** The local synthetic Worker exercises production clients, and the built-in account-free Demo has its own acceptance. Public Worker routes remain disabled; no public deployment or accepted connected reviewer endpoint exists in this evidence.

**Required inputs and next action:** The service owner must establish an authorized deployment target and hostname, availability/lifecycle ownership, cost/abuse bounds and logging/retention facts. Once that concrete target is authorized, deploy the synthetic service and verify ordinary-internet trusted HTTPS plus the final normal Release sign-in/import, correction, cancel/save, relaunch, forget and recovery paths. Do not substitute a private server, Tailscale or credentials retrieved from a personal account.

**Completion evidence:** A reachable synthetic service and final-build production-client results, with dedicated reviewer details supplied only through App Store Connect review fields. Offline Demo and local HTTP checks do not establish public connected access.

### Live provider qualification

**Verified:** Direct Beszel, bounded import accounting and synthetic contracts have separately scoped evidence. They do not establish universal Homepage parity or the independent Homepage-to-Beszel route.

**Required inputs and next action:** Obtain the exact installed versions, widget/field configuration and an already-authorized credential reference for the server-side Homepage-to-Beszel widget; then compare browser, proxy and native values at matched sample times. Resolve the queue adapter's authorization-required response and obtain valid affected memory measurements with their measurement timestamps. Wait for those prerequisites before repeating known failing calls.

**Completion evidence:** Scoped source-to-native field accounting and matched deployed settings/layout/provider comparisons, including explicit unavailable/null outcomes. Never turn missing measurements into zero/demo values or silently omit fields. An internal beta must disclose any still-unqualified provider paths.

### Submission material and final acceptance

**Unknown inputs:** Final support/privacy destinations, review contact, service logging/retention facts and required store declarations.

**Next action:** The release owner supplies those facts; engineering prepares truthful build-matched screenshots, reviewer instructions and declarations from them. Retain the physical/accessibility limits in the gate table above when assessing the final candidate.

**Completion evidence:** Working approved destinations/contact details, accurate service/data declarations, assets matching the final distribution build and accepted connected review access. No store upload, submission, public deployment or final release acceptance is claimed by this preparation register.

## Scope boundaries

iCloud sync is a future enhancement without an approved design, not a launch gate.
Layouts and credentials are device-local; no synchronization entitlement is included.
Other Apple-platform targets are experimental and unqualified for release.
Android is not a supported target of this candidate.
Full live Homarr support and universal provider fidelity are not claimed.

No upload, submission, public hosting or final release acceptance is asserted here.
Use the [reviewer guide](reviewer-guide.md) as preparation; verify its labels against the final normal Release.
