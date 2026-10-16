# Local setup

Use macOS, Xcode with the tvOS SDK and Swift 6. Open `BeszelTV.xcodeproj`, choose the `BeszelTV` scheme and an installed Apple TV simulator. tvOS 17 is the package minimum; CI currently runs on macOS 15. Other Apple targets are experimental.

The repository includes the generated project. If changing target membership, install XcodeGen separately, edit `project.yml`, run `xcodegen generate`, and inspect the generated diff. Do not commit personal signing teams or provisioning profiles.

For fixture-backed checks, follow [testing](testing.md); no server or account is required. A build alone does not establish a working connected dashboard. Use the app’s connection UI for an authorized self-hosted server, with its root origin (for example `https://monitoring.example.com`), account and password. This is illustrative, not a reachable review service. HTTP is supported for self-hosted setups but does not encrypt credentials or metrics in transit; use HTTPS where available. Never paste actual credentials into issues or commit them to a sample configuration.

Homepage is a separate source integration and must be checked separately from direct Beszel. Homarr currently has bounded offline import compatibility only. Review [architecture](architecture.md) before adding a provider.

Keep personal configurations and sessions intact during development. Use a separate simulator or dedicated test profile for destructive/reset scenarios. Physical device signing and TestFlight require owner-controlled account access and explicit distribution authorization.
