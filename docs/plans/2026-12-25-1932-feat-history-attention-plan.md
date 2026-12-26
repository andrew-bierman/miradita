---
title: "Miradita: A Wall Dashboard You Can Trust, History and Attention - Plan"
type: feat
date: 2026-12-25
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Miradita: A Wall Dashboard You Can Trust, History and Attention - Plan

## Goal Capsule

- **Objective:** A homelab owner glances at Miradita and knows what needs attention and what happened overnight, for weeks without a new sign-in.
- **Means:** Renew and verify the Beszel session (KTD2), isolate failures per computer and source (KTD3), load Beszel's longer history (KTD4), and compute one attention list (KTD5).
- **Authority hierarchy:** Requirements R1-R17 win on behavior, KTD1-KTD6 on mechanism.
- **Stop conditions:** Stop and report if a change needs signing, App Store Connect or an Apple account, or if a fix would discard a saved layout, source or session.
- **Execution profile:** Four PRs. PR1 is test-only. PR2, PR3 and PR4 are stacked.
- **Finisher:** `ce-work` implements and runs `ce-code-review` on every PR. PR1 may merge once review and checks are clean, if `git diff --name-only origin/main...HEAD` matches no `paths` entry in `testflight.yml`. Merging any other PR uploads a TestFlight build, so leave each open, reviewed and green for the owner's yes, and stack the next on it.

---

## Product Contract

### Summary

After its Beszel token expires, a wall dashboard says "No hosts visible". One broken computer stops all of them from updating. Charts stop at one hour.
This plan fixes those, adds 30 days of history and an Attention list, and proves real sign-in on iPhone.

### Problem Frame

Everything below was read at `33d7411`, the head of `main`.

- **Silent expiry.** No code calls PocketBase's `auth-refresh`. `BeszelClient.validateSession` lists `systems`, and `send` treats only 401 as expired. PocketBase answers an expired token on a list with 200 and no items, so the app reports no hosts. Its default token life is five days.
- **All or nothing.** `BeszelClient.fetch` loads each computer's history one after another, and one error discards every computer. `OperationalStore.refresh` awaits each Homepage source in turn, up to 15 seconds each.
- **One hour only.** `fetch` asks only for `1m` records. Beszel also keeps `10m`, `20m`, `120m` and `480m` averages for 12 hours, 24 hours, 7 days and 30 days.
- **Paused reads as down.** `DashboardHostSummary`, `DashboardHostGroupSummary`, Watch and Vision show every status except `up` as "Down", but Beszel also has `paused` and `pending`.
- **Sample data after expiry.** When a session ends, `synchronizeSession` calls `useDemo()`, which replaces real computers with sample ones.
- **Vision does not build.** `HostMetricsDetail.swift` uses `dashboardCardSurface()` and `DashboardCanvasBackdrop` from `DashboardDesign.swift`, which the `MiraditaVision` target does not include. No workflow builds Vision or Watch.
- **Thin E2E.** iPhone and Mac suites use sample data only. Real sign-in runs on tvOS only, against a server that, unlike PocketBase, answers 401 for a bad token. `DashboardCustomizationUITests` and the Watch suite never run in CI.

### Requirements

**Session**

- R1. A Beszel session renews itself while the app is used, without asking for a password.
- R2. An expired or revoked session says to sign in again. It never looks like an account with no computers.
- R3. If the hub is unreachable during renewal, the saved session and last known values stay.
- R4. After expiry the dashboard keeps the last known computers, marked as such. Sample data appears only before any sign-in, or after "Disconnect and forget".

**Failure isolation**

- R5. If one computer's history cannot load, that computer keeps its current readings and earlier history with a notice, and all others update.
- R6. A source that never answers delays no other: with ten sources, nine update within five seconds.

**History**

- R7. Detailed metrics offers 1 hour, 12 hours, 24 hours, 7 days and 30 days for every metric it can chart.
- R8. The chart states the peak value and when it happened, in the device's locale and time zone.
- R9. Missing samples show as gaps. Loading, empty and failed ranges say so, and a failure offers Retry and keeps the previous chart.

**Attention**

- R10. The dashboard shows what needs attention, most severe first, and opens a list with the reason and start time of each item.
- R11. The list includes active Beszel alerts, computers that are down or not reporting, failing Homepage sources, and warning or critical health items.
- R12. The app never says "All clear" from stale, partial or failed data; it says what it could not check.
- R13. Recently resolved Beszel alerts show when they started and ended.

**Status and polish**

- R14. Up, down, paused, pending and unknown have their own words and symbols on every platform, not color alone.
- R15. New controls work with the Siri Remote, keyboard and VoiceOver, and at accessibility text sizes.

**Proof**

- R16. iPhone journeys cover sign-in, relaunch, outage, recovery, expiry and forget over real HTTP against a hub that follows PocketBase's rules.
- R17. CI builds every Apple target and runs the Watch and tvOS editing suites.

### Key Decisions

- **Attention uses Beszel's own alerts, not new thresholds.** Thresholds stay in one place. (planner's proposal) Governs R10, R11.
- **Long history lives in Detailed metrics, not on cards.** Polling stays small. (planner's proposal) Governs R7.

### Acceptance Examples

- AE1. Covers R2. Given an expired token and a list that returns 200 with no items, the app says to sign in again, not "No hosts visible".
- AE2. Covers R2. Given a valid session with no computers, the app shows "No hosts visible" and stays signed in.
- AE3. Covers R5. Given one history request of three returning 500, two computers update, and the third shows its new CPU value, old chart and a notice.
- AE4. Covers R8. Given a 91 percent CPU peak at 03:12, the 24 hour chart reads "Peak 91% at 3:12 AM" in a US locale.
- AE5. Covers R12. Given no active alerts and one failed source, the list names that source and does not say "All clear".

### Scope Boundaries

- PR #83 (iCloud sync, issue #20) is in progress. Do not push to its branch, or edit its files in PR1-PR3: `App/MiraditaApp.swift`, `App/DashboardSettingsView.swift`, `App/SyncHistorySettingsView.swift`, `Miradita.xcodeproj/project.pbxproj`, `DashboardConfiguration.swift`, `DashboardSync*.swift`, `DeploymentStore.swift`, `ICloudSyncHistory.swift`, `docs/architecture.md`, `docs/setup.md`.
- Issues #13 and #47, signing, store listing and review are the owner's.
- Out: sync, live accounts on Watch and Vision, Beszel containers, writing to Beszel, and push notifications.

### Open Questions

Deferred:

- Should iPhone and Mac allow plain HTTP to a DNS name such as `http://beszel.lan`? They allow local networking only; Apple TV allows any load. Default: change no policy, and make the message say what works (U7).

---

## Planning Contract

### Key Technical Decisions

- KTD1. **One stateful hub fixture at `scripts/fixtures/beszel_hub.py`.** Standard library, loopback only. It copies PocketBase: a bad token on a list gets 200 with no items, `auth-refresh` gets 401, and filters on `system`, `type` and `created` apply. `/__fixture__/` routes switch scenarios and return request counts. It is not in `tools/`, because a change there starts a TestFlight upload.
- KTD2. **`auth-refresh` is the only proof that a session is valid.** Use it on restore, when a systems list comes back empty, and after a successful refresh if the last renewal is over 12 hours old. Save the new token under the same identity. Only a 401 from it ends a session; 403, 404 and transport errors keep it.
- KTD3. **At most six requests run at once, and each result is applied when it lands.** Use one task group per refresh in `BeszelClient` and `OperationalStore`, keeping today's generation and sequence guards. An authentication failure, or every history request failing, still fails the whole refresh.
- KTD4. **A host snapshot carries a handle to its older history.** Add `HostHistoryArchive`, a `Sendable` protocol, and an optional `archive` on `HostSnapshot`. `BeszelClient` and `FixtureProvider` supply it. `HostMetricsDetail` then needs no change in the views that pass it a host.
- KTD5. **Attention is a pure function in `DashboardCore`.** Input: hosts, alerts, source snapshots, refresh errors and the time. Output: ordered items, recent items and a coverage state. Views only render it.
- KTD6. **No new Swift file in an Apple target before PR4.** Each needs a `project.pbxproj` edit, which PR #83 also makes. New package test files are safe; SwiftPM finds them.

### Assumptions

- Hosted `macos-26` has watchOS and visionOS runtimes. If not, add `xcodebuild -downloadPlatform`.
- `NSAllowsLocalNetworking` permits `http://127.0.0.1` on iPhone. If not, have the fixture report `http://localhost`.
- Older Beszel has no `alerts_history`. A 404 means "not supported by this hub", never "no alerts".

### Risks & Dependencies

| Risk | Mitigation |
| --- | --- |
| A signed-in test leaves a session that breaks later sample-data tests | Turn Remember off except in the relaunch test, and forget the session in teardown |
| `DashboardCustomizationUITests` may have drifted | Fix selectors, or the app when it is wrong. Never drop an assertion |

### Sources

- Beszel: `internal/records/records_deletion.go` for retention, `internal/hub/collections.go` for list rules, `alerts_history` in `internal/migrations/` (fields `system`, `name`, `monitor_name`, `value`, `created`, `resolved`).
- PocketBase: `loadAuthToken` in `apis/middlewares.go` ignores a bad token.
- `tools/tests/test_workflow_e2e.py` pins both workflows. `test_e2e_script.py` pins the run order and Mac test count; no workflow runs it.

---

## Implementation Units

Bare file names are in `Sources/DashboardCore`, `Tests/DashboardCoreTests` or `MobileUITests`. `project.pbxproj` is in `Miradita.xcodeproj`.

### PR1: Prove the real Beszel path

Waits on: nothing.

### U1. A hub fixture that behaves like Beszel

- **Goal:** Tests can reproduce a real hub, including expiry.
- **Requirements:** R16
- **Dependencies:** none
- **Files:** new `scripts/fixtures/beszel_hub.py`, new `scripts/fixtures/test_beszel_hub.py`, `.github/workflows/ci.yml`
- **Approach:** Per KTD1. Serve three computers, all five record types, a known 24 hour peak, and active and resolved alerts. Scenarios: healthy, offline, expired, one history failing, one down, one paused, no computers. Print the ready line that `start_fixture` reads. Add a step to the `portable` job.
- **Test scenarios:**
  - Expired token: `systems` returns 200 with no items; `auth-refresh` returns 401.
  - A `type` filter for `20m` with a `created` bound returns only matching rows, newest first.
- **Verification:** `python3 -m unittest discover -s scripts/fixtures -p 'test_*.py'` passes on Linux.

### U2. iPhone journeys over real HTTP

- **Goal:** The phone app is proved against a hub.
- **Requirements:** R16
- **Dependencies:** U1
- **Files:** `scripts/e2e`, `DashboardMobileUITests.swift`, `docs/testing.md`
- **Approach:** Start the hub inside the existing iOS run and pass `TEST_RUNNER_MIRADITA_HUB_ORIGIN`. Keep one iOS `xcodebuild` call and the current test class, so `test_e2e_script.py` stays right. A missing origin fails the test.
- **Test scenarios:**
  - Sign in by typing, see three hub computers, and open one's live history.
  - A wrong password shows the rejected message and keeps the form.
  - Remember, then relaunch: signed in, and the hub counted one password request.
  - Outage: last known values stay with a notice; recovery clears it.
  - Disconnect and forget, relaunch: only sample data appears.
- **Verification:** The iOS run has zero skips.

### U3. Run platforms in parallel

- **Goal:** E2E has room for more journeys.
- **Requirements:** R17
- **Dependencies:** none
- **Files:** `.github/workflows/e2e.yml`, `docs/testing.md`
- **Approach:** Give the `e2e` job a `fail-fast: false` matrix that runs `python3 scripts/e2e --platform`. The last `main` run took 80 minutes. Keep the job name, gate and time limit.
- **Test scenarios:** `test_workflow_e2e.py` passes unchanged.
- **Verification:** Three green jobs.

### PR2: Keep telling the truth

Waits on: PR1 to merge first.

### U4. Sessions that renew and expire honestly

- **Goal:** AE1 and AE2 hold, and a session in use never lapses.
- **Requirements:** R1, R2, R3
- **Dependencies:** U1, U2
- **Files:** `BeszelClient.swift`, `BeszelSession.swift`, `BeszelSessionTests.swift`, `ClientTests.swift`, `tools/test-beszel-session-server.py`, `DashboardMobileUITests.swift`
- **Approach:** Per KTD2. Start due renewals from `handleSuccessfulFetch()`, which the app already calls. Save only if the operation generation and identity are unchanged. If saving fails, keep the new token in memory and retry when next due. Add the refresh route to the tvOS session fixture.
- **Test scenarios:**
  - Restore renews once and stores the new token; an injected clock past 12 hours renews again.
  - Disconnect during a renewal never writes the token back.
  - Transport error, 403 and 404 keep the session; 401 removes it.
  - Without Remember, renewal writes nothing to the Keychain.
  - iPhone E2E: AE1, then sign in again and recover.
- **Verification:** `validateSession` no longer lists `systems`.

### U5. One failure stays one failure

- **Goal:** AE3 and R6 hold.
- **Requirements:** R5, R6
- **Dependencies:** U4
- **Files:** `BeszelClient.swift`, `OperationalStore.swift`, `Models.swift`, `App/HostMetricsDetail.swift`, `ClientTests.swift`, `OperationalStoreTests.swift`, `PollLifecycleTests.swift`
- **Approach:** Per KTD3. The client actor keeps the last good history per computer and marks the snapshot when it reuses it. Then it takes the sample time from the system record, so fresh readings are not called stale.
- **Test scenarios:**
  - One history request of three fails; all three fail; one returns 401.
  - A computer removed from the hub leaves no cached history.
  - Ten sources, one gated: nine publish before the gate opens, with at most six in flight.
  - Cancel and restart publishes only the newer results.
- **Verification:** AE3 passes on the iPhone against the hub.

### PR3: See what happened overnight

Waits on: PR2. Stack on its branch; merge after it.

### U6. Load longer history

- **Goal:** The app can read every record type that Beszel keeps.
- **Requirements:** R7, R9
- **Dependencies:** U4, U5
- **Files:** `Models.swift`, `BeszelClient.swift`, `FixtureProvider.swift`, `MetricSeries.swift`, new `HostHistoryRangeTests.swift`
- **Approach:** Per KTD4. A range owns its record type, sample interval and span. Bound the query by `created` and ask for 100 rows, which covers every range. Generalize gap detection to 1.5 times the interval, keeping `oneMinutePoints` as a wrapper. Load on demand, and keep a result for one sample interval.
- **Test scenarios:**
  - Each range sends the right `type`, bound and authorization header.
  - A missing 20 minute sample splits the line; normal jitter does not.
  - Changing range quickly shows only the last choice.
- **Verification:** The 30 second poll requests only `1m`.

### U7. Range picker, peak and clear states

- **Goal:** A person picks CPU and 24 hours and reads when the peak was, on every live platform.
- **Requirements:** R7, R8, R9, R14, R15
- **Dependencies:** U6
- **Files:** `App/HostMetricsDetail.swift`, `App/DashboardWidgetViews.swift`, `App/DashboardHostGroupSummary.swift`, `WatchApp/MiraditaWatchApp.swift`, `VisionApp/MiraditaVisionApp.swift`, `Models.swift`, `App/Localizable.xcstrings`, `DashboardMobileUITests.swift`, `UITests/ViewModeUITests.swift`
- **Approach:** A segmented picker with the identifier `detail-range-picker`, hidden when a host has no archive. Build the metric list from the loaded range and keep the selected metric when it still exists. Show dates on the axis for 7 and 30 days. Put R14's words and symbols in one `HostState` type. Reword the -1022 error to suggest HTTPS, a `.local` name or an IP address.
- **Test scenarios:**
  - iPhone E2E: 24 hours shows the hub's known peak (AE4) after one `20m` query; 7 days keeps the metric; a failure keeps the old chart, and Retry works.
  - Apple TV: the picker is reachable by remote, and Back returns focus.
  - A paused computer reads "Paused" and never "Down".
  - Accessibility audit at the largest text size and right-to-left.
- **Verification:** No `status == "up" ? "Up" : "Down"` remains in the listed files.

### PR4: Know what needs attention

Waits on: PR3, stacked on its branch, and PR #83 to merge or close. If #83 is still open when PR3 is ready, merge its head into the new branch, open PR4 as a draft and name #83 as a dependency.

### U8. Alerts and the attention evaluator

- **Goal:** One tested answer to "what is wrong".
- **Requirements:** R10, R11, R12, R13
- **Dependencies:** U5
- **Files:** new `Attention.swift`, `Models.swift`, `BeszelClient.swift`, `DashboardStore.swift`, `FixtureProvider.swift`, `project.pbxproj`, new `AttentionTests.swift`
- **Approach:** Per KTD5. Read the newest 50 `alerts_history` rows after hosts load; an empty `resolved` means active. A failed alert read never fails the host refresh. A `Status` alert and a down computer make one item. Show unknown alert names as sent, with no unit. Paused computers are not items.
- **Test scenarios:**
  - AE5; ordering by severity, then start time; merge of `Status` with a down host.
  - Alert read failed: coverage is partial and earlier alerts are marked last known.
- **Verification:** `Attention.swift` imports only Foundation.

### U9. Attention on every screen

- **Goal:** Two presses reach the computer that needs attention.
- **Requirements:** R10, R12, R13, R15
- **Dependencies:** U8
- **Files:** new `App/AttentionView.swift`, `App/MiraditaApp.swift`, `project.pbxproj`, `App/Localizable.xcstrings`, the iPhone, tvOS and Mac UI suites
- **Approach:** Show a one-line strip above the cards only when there are items. Give iPhone an Attention tab with a badge and the Mac a sidebar row with a count. On Apple TV the strip takes focus in Edit and with VoiceOver. The list has Active, Recent and "Could not check", and rows open the computer. With no alerts set up, say that thresholds are set in Beszel.
- **Test scenarios:**
  - iPhone against the hub: an alert appears, opens its computer, resolves and moves to Recent.
  - Apple TV passive View shows the strip and has no focused button; Edit can open it.
  - Mac: keyboard only, from sidebar row to computer and back.
  - Healthy sample data shows no strip, and existing layout tests pass unchanged.
- **Verification:** VoiceOver reads each row as one element with severity, reason and start time.

### U10. Expired sessions keep real computers on screen

- **Goal:** Sample data never stands in for a real home.
- **Requirements:** R4, R14
- **Dependencies:** U4, U9
- **Files:** `App/MiraditaApp.swift`, `BeszelSession.swift`, `DashboardStore.swift`, `BeszelSessionTests.swift`, `DashboardMobileUITests.swift`
- **Approach:** Give the session coordinator an ended-by-expiry state. In it, keep the store's hosts, mark them last known and offer "Sign in again". After a relaunch, show the sign-in prompt and no sample computers. Use `HostState` in `HostCard`, the sidebar and the Computers list.
- **Test scenarios:** Expire while viewing; expire then relaunch; a different account shows none of the old computers; forget returns to sample data.
- **Verification:** `useDemo()` is reached only under R4.

### U11. Build and test every Apple target

- **Goal:** No target or editing journey can break unseen.
- **Requirements:** R14, R17
- **Dependencies:** U3, U7
- **Files:** `project.yml`, `project.pbxproj`, `scripts/e2e`, `tools/tests/test_e2e_script.py`, `.github/workflows/e2e.yml`, `.github/workflows/ci.yml`, `WatchUITests/DashboardWatchUITests.swift`, `UITests/DashboardCustomizationUITests.swift`
- **Approach:** Add an unsigned Vision build, see it fail, then add `DashboardDesign.swift` to that target. Add `watchOS` to the runner and matrix. Add a tvOS run for `DashboardCustomizationUITests` with `tools/test-source-fields-server.py`, outside the serverless `MiraditaCloud` plan. Run the runner tests in `portable`.
- **Test scenarios:** Vision builds in Release; the Watch suite and all five customization tests run; a skip fails the run; the runner test asserts each new call.
- **Verification:** CI lists every new suite as passed.

---

## Verification Contract

| Check | Command | Where |
| --- | --- | --- |
| Hub fixture | `python3 -m unittest discover -s scripts/fixtures -p 'test_*.py'` | Linux or macOS |
| Repository guards | `python3 -m unittest discover -s tools/tests -p 'test_[enw]*.py'` | Linux or macOS |
| Package tests | `swift test` | macOS or CI |
| UI journeys | `python3 scripts/e2e --platform iOS`, then `tvOS`, `macOS` and `watchOS` | macOS or CI |
| Vision | `xcodebuild -scheme MiraditaVision -destination 'generic/platform=visionOS Simulator' CODE_SIGNING_ALLOWED=NO build` | macOS or CI |
| Whitespace | `git diff --check origin/main...HEAD` | anywhere |

Hosted macOS jobs are the native proof; the repository is public. A skip is not evidence. Record the tested SHA in each PR.

### Polish checklist

- iPhone, iPad, small Mac window and Apple TV, light and dark: no clipped picker, strip or peak line.
- Loading, empty, offline, expired and partial states each say what to do next.
- Long names, 30 alerts and right-to-left text do not break rows.
- Switching range does not move the page, and respects Reduce Motion.
- New strings are in `Localizable.xcstrings`, with plurals for counts.

## Definition of Done

- R1-R17 are met, and each acceptance example has a named automated test.
- Every PR has a completed `ce-code-review` with no unresolved P0-P2 finding, and all checks pass on its head.
- PR1 is merged. PR2, PR3 and PR4 are open and green, each saying that its merge uploads a TestFlight build.
- `docs/testing.md`, `docs/demo-coverage.md` and `docs/ROADMAP.md` describe the journeys that now run.
- Abandoned attempts are gone from the diff.
- The final report lists the owner's merges, the open question and physical-device checks.
