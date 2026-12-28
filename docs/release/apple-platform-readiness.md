# Apple-Platform Readiness & tvOS Polish

Owner issue: [#11](https://github.com/andrew-bierman/miradita/issues/11) (related: [#2](https://github.com/andrew-bierman/miradita/issues/2) Beszel charts, [#19](https://github.com/andrew-bierman/miradita/issues/19) release tracker).

## 1. Per-Platform Readiness (Tracked Independently)

| Target | Platform | Status | Notes & Remaining Gates |
| --- | --- | --- | --- |
| `Miradita` | tvOS (`17.0+`) | **Release focus** | Horizontal 594/594 grid centering, 60pt safe-top clearance, native focus/overflow scrolling, Swift Charts, and `ViewModeUITests` verified. Spoken VoiceOver, physical icon/parallax, and full physical Demo walkthrough remain open. |
| `MiraditaMobile` | iOS / iPadOS (`17.0+`) | **Experimental** | `MobileUITests` and iPhone Duo adaptive vertical-bar rules exist; full physical iPhone/iPad qualification remains separate. |
| `MiraditaMac` | macOS (`14.0+`) | **Experimental** | `MacUITests` and sidebar navigation exist; macOS distribution signing and physical verification remain separate. |
| `MiraditaWatch` | watchOS (`10.0+`) | **Experimental** | `WatchApp` + `WatchUITests` target exists in `project.yml`; not part of tvOS release acceptance. |
| `MiraditaVision` | visionOS (`1.0+`) | **Experimental** | `VisionApp` target exists in `project.yml`; not part of tvOS release acceptance. |

Shared `DashboardCore` compilation or passing package tests never implies cross-platform release readiness.
