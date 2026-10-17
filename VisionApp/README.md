# visionOS preview

`MiraditaVision` is a visionOS 1+ SwiftUI window app. A native resizable window presents adaptive sample-host cards and reuses HostMetricsDetail for metrics, optional capabilities and history selection. It shares DashboardStore, FixtureProvider and MetricFormatting. It does not introduce immersive scenes, world sensing or headset permissions.

Source labels explicitly identify sample data and unavailable live-account setup. Demo scenes exercise healthy, down, stale, empty and simulated-error states. Activation and manual refresh update samples; this does not verify live networking or reconnect behavior.

## Verification status

Before the product rename, the attempted `BeszelVision` scheme build with destination `generic/platform=visionOS Simulator` is **blocked before compilation**. `.build/vision-native-build.log` reports that visionOS 26.5 is not installed and exposes no eligible destination. A subsequent direct-target SDK-only build **succeeded**, recorded in `.build/vision-sdk-build.log`. It produced the unsigned simulator app `.build/VisionSDKProducts/Debug-xrsimulator/BeszelVision.app`. No rendered visionOS UI, gaze/pinch interaction or headset acceptance has been verified.

The current equivalent of that successful build-only command is below. It selects the target and installed SDK directly, without scheme destination resolution. It does not install or download a runtime:

```sh
xcodebuild -project Miradita.xcodeproj -target MiraditaVision \
  -configuration Debug -sdk xrsimulator26.5 \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO \
  SYMROOT="$PWD/.build/VisionSDKProducts" \
  OBJROOT="$PWD/.build/VisionSDKIntermediates" build
```

The unsigned SDK-only compilation does not establish rendered UI or execution. Runtime and interaction verification remain blocked by the missing visionOS runtime. Target-specific app icons and translated new strings remain release work.
