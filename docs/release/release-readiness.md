# Release readiness — preparation draft

Miradita is a native SwiftUI and Swift Charts dashboard, focused on Apple TV.
TestFlight comes first, with App Store preparation in parallel.
**This is not an accepted release or submission-ready checklist.**
This register records evidence through source revision `a753564`; current hosted CI and physical acceptance are reported on the pull request and owning release tracker.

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
| Review-fix Core checks | 56 targeted tests passed at the review-fix input set committed in `3b71466`. Later recovery-route text changed in two Core files; final hosted package checks must validate the submitted revision. Not a native or final full-package result. |
| Earlier local export `839c523` | 464 XCTest cases: 461 passed, 3 expected skips; plus 7 formatter tests passed. Earlier revision only. |
| Earlier local API/compile checks | Named production Swift-to-local-Worker HTTP test passed once; locked Node handler, bundle and actual runtime checks and unsigned tvOS Simulator Release compilation passed at the earlier export. |
| Public `3b71466` native interval | 9 cases: 4 passed, 5 driver/assertion failures. The interval is not accepted as a passing full suite. |
| `e8a4df3` targeted native interval | All five cases passed with no skips: second-generation reimport, gallery drilldown, complete ordinary Demo preservation, source/privacy navigation and configured-source identity/authorization. |
| Bounded rendered review | 28 originals from `3b71466` and 58 from `e8a4df3` reviewed individually. Actual images exposed Settings compression and a scrolled host-title overlap despite functional passes. Fresh originals at `573a8c0` confirm both fixes; the complete affected flow passed at `46cf377` with the same app binary. |
| Final affected native flow `46cf377` | Passed in 94.357 seconds, no skips: focused Settings gear, ordinary Demo host details, CPU/Memory/System scrolling, Back to Settings, privacy path, header Done, Edit Done, clean View and original card geometry within one point. |
| Fresh protected-source native flow `a753564` | Passed in 770.050 seconds: 1 pass, 0 failures, 0 skips. Production clients called a synthetic localhost Worker through wrong/correct Basic auth, Cancel, Remember off/on, relaunch, protected import, field save/restore, Forget, bearer preview and final Forget with anonymous state and zero saved credential references. The previous `f2d06f0` runner abort occurred before credential entry; exact-label predicates fix its 129-character query without shortening assertions or waits. |
| Physical-build source preparation | All 133 production files match the clean private candidate byte-for-byte and by mode; project identity and unrelated work remain preserved. Normal Release physical acceptance has been handed to the sole device owner. Source alignment is not a build, installation or physical result. |
| Latest recorded physical revision `9507c05` | Its planned 15-minute soak failed after 414.909 seconds. It is not the current candidate; no current post-fix physical soak is recorded. |

Synthetic native checks use Debug with Release capabilities on a tvOS 26.5 Simulator.
They are distinct from normal Release, real upstream data and physical-device acceptance.
Static image review does not prove animation, spoken VoiceOver, all-day operation or complete E2E behavior.
Coverage figures must retain their exact production target, denominator, revision and interval; no universal coverage claim is made.

## Remaining engineering and release gates

| Gate | Required completion |
| --- | --- |
| Native verification boundary | The fresh protected-source journey passed on `a753564` without skips or assertion weakening. Simulator evidence does not establish physical remote typing, real account acceptance or all-day stability. |
| Visible polish | Gear and host-title corrections are visually accepted in actual originals; the screenshot gallery remains synthetic simulator evidence. Final physical rendering remains separate. |
| Final exported verification | Require the final pull-request head to pass the configured package/API/Worker and unsigned tvOS Release checks. Follow the actual hosted result on the pull request; earlier local figures do not substitute for it. |
| Physical acceptance | Normal Release on the current candidate: remote/input, View/Edit/Settings, persistence, restore, recovery and a sustained 15-minute observation; retain genuine network/wake and enabled-accessibility gaps separately. |
| Live Homepage fidelity | Complete scoped source-to-native accounting and deployed settings/layout/provider comparisons; retained inventory and direct Beszel success do not prove universal Homepage parity. |
| Homepage-to-Beszel route | A working server-side widget with an already authorized credential reference, installed versions and exact widget/field configuration; compare browser, proxy and native values at matched sample times independently of direct Beszel. No secret retrieval is needed. |
| Upstream source prerequisites | Resolve the queue adapter's authorization-required response; obtain valid memory measurements and their measurement timestamps from the affected resource source. Missing/null values cannot establish parity or become zero/demo values. |
| Reviewer access | Accept the ordinary Release demo walkthrough and a trusted-HTTPS synthetic service on ordinary internet. Local implementation is not public reachability. |
| Distribution | Verify app record, role, agreements, distribution provisioning, signed archive/export and final build identity. Existing development signing does not prove these permissions. |
| Submission material | Final support/privacy destinations, review contact, service logging/retention facts, truthful assets and required store declarations. These facts remain unknown or unverified, not presumed absent. |

The local Worker exercises production clients with synthetic API calls.
Its public routes remain disabled; no publicly deployed or accepted reviewer service is claimed.
Provisioning still needs a concrete authorized target, hostname, cost/abuse bounds, availability owner and lifecycle.
Do not publish a personal service or depend on a private network to fill this gap.
Any dedicated reviewer credentials belong only in App Store Connect review fields.

The configured CI workflow uses Node 24, locked Worker dependencies, handler/bundle/runtime checks,
one instrumented package run requiring the named Swift HTTP test to pass, and an unsigned tvOS Release build.
A configured workflow is not an actual passing hosted run.
Unsigned compilation does not establish signed session storage, native interaction or distribution readiness.

## Scope boundaries

iCloud sync is a future enhancement without an approved design, not a launch gate.
Layouts and credentials are device-local; no synchronization entitlement is included.
Other Apple-platform targets are experimental and unqualified for release.
Android is not a supported target of this candidate.
Full live Homarr support and universal provider fidelity are not claimed.

No upload, submission, public hosting or final release acceptance is asserted here.
Use the [reviewer guide](reviewer-guide.md) as preparation; verify its labels against the final normal Release.
