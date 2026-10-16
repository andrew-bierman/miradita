# Testing and evidence

Run from the repository root:

```sh
swift test --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project BeszelTV.xcodeproj -scheme BeszelTV -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

These match `.github/workflows/ci.yml`. The second command proves compilation only. Simulator Keychain UI tests require the correctly signed test build; an unsigned compile is not a session test. Select an installed simulator and the relevant UI test in Xcode for interactive regression work. Do not run physical tests concurrently with another device owner.

For every changed path, record source revision, build configuration/digest, device/OS, live versus synthetic data, input method, exact outcomes and limits. Use passed/failed/blocked/not-run; skipped opt-in tests are not passes. Real remote key selection, injected text, secure test handoff and iPhone keyboard are different evidence.

Use deterministic fixtures for loading, invalid configuration, auth failure, offline/stale and recovery scenarios. Preserve personal settings and test in isolated state. Keep credentials out of arguments, logs, screenshots, accessibility dumps and XCTest attachments; never publish raw result bundles from authenticated runs.

## Checkpoint

Source `6cc7ee2d2c0fbbd62019b1c101ab7d60b9b7332a`: 242 XCTest cases, 3 skips, 0 failures; seven formatter tests and unsigned Release build passed. [CI 38957798097](https://github.com/andrew-bierman/miradita/actions/runs/38957798097) passed.

The implementation owner separately verified a clean physical Release with two real hosts, 60 history points each, detail/back, three refreshes plus 35 seconds across polling with zero card shift, background/foreground and existing-session relaunch (77.871 seconds). This bounded stability receipt does not prove all-day use, complete configuration flows or the newer View/Edit/Settings UI. The latter still requires physical acceptance before user review.

TestFlight is the first distribution milestone. A signed distribution archive, ordinary-internet reviewer access and owner authorization remain separate gates. See the [canonical acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19).
