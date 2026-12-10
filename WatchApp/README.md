# Watch preview

`MiraditaWatch` is an independent watchOS 10+ SwiftUI app. It uses the shared DashboardStore, FixtureProvider, models, unit formatting and gap-aware chart series. Native List navigation exposes host status, sample age, CPU/RAM/storage/network, and CPU history with a numeric range.

The source is explicitly sample data. Demo scenes exercise healthy, down, stale, empty and simulated-error states. Refresh occurs when activated or requested; no background monitoring, complication, WatchConnectivity, account setup or credential transfer is implemented. A simulated error is resolved by selecting Healthy, not by changing networking.

Build through the root Xcode lane using scheme MiraditaWatch, destination `generic/platform=watchOS Simulator`. Installed Watch runtime can support separate simulator interaction verification; syntax parsing alone is not that verification. Target-specific app icons and translated new strings remain release work.
