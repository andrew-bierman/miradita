# Miradita product identity

The Xcode project, tvOS target, ordinary shared scheme and app product are `Miradita.xcodeproj`, `Miradita` and `Miradita.app`. The Swift entry point and package are `MiraditaApp` and `Miradita`. Companion targets use `MiraditaMobile`, `MiraditaMac`, `MiraditaWatch` and `MiraditaVision`; their display name remains Miradita. The Cloud scheme stays `MiraditaCloud`.

`CloudDebug` and `CloudRelease` use the production identifier `com.biermancollective.miradita.app` for the tvOS, iOS and macOS apps. Ordinary Debug/Release configurations keep the engineering identifiers below. Production app/product naming is Miradita. A previously built or validated archive remains bound to its original source and product names; this rename requires a new build before distribution.

## Engineering compatibility

The existing engineering identifiers are deliberately unchanged: `local.miradita.BeszelTV`, `local.miradita.BeszelMobile`, `local.miradita.BeszelMac`, `local.miradita.BeszelWatch`, `local.miradita.BeszelVision`, `local.miradita.BeszelMacUITests` and `local.miradita.BeszelWatchUITests`. The existing inherited UI-runner bundle settings also remain unchanged. These are installation and Keychain namespaces, not product labels. Changing them would create separate installations and prevent the renamed engineering app from finding its saved session. They are kept as literal identifiers rather than disguised or encoded strings.

Provider names such as Beszel still identify the actual supported upstream service. Provider model types, credential namespaces and saved preference keys are not rebranded. Historical plans, source-bound reports and old artifact paths retain their actual names; they do not describe the current product naming.

## Test and Cloud callers

Test-only environment options previously prefixed `BESZELTV_` now use `MIRADITA_`, with the same suffixes, required values and safety guards. Update external test drivers when reusing them with this revision. The selected Cloud plan still supplies `SOURCE_FIELDS_DISPOSABLE_SIMULATOR=1` unchanged.

The Cloud test plan identifies `MiraditaUITests` inside `Miradita.xcodeproj`, using the regenerated target identifier. Existing service workflows must select the renamed project container while retaining the manual simulator-only Build/Test actions, test plan and signing boundaries. A source rename alone does not rename the service-side Cloud product label or update its saved container path; the release tracker records that separate service verification.
