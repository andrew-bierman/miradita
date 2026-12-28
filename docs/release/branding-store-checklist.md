# Branding & Store Presentation Audit

Owner issue: [#18](https://github.com/andrew-bierman/miradita/issues/18).

## 1. Product Identity & Assets

- **Targets & Bundle ID**: `Miradita.xcodeproj` (`Miradita`, `MiraditaMobile`, `MiraditaMac`, `MiraditaWatch`, `MiraditaVision`), production bundle ID `com.biermancollective.miradita.app` (`docs/release/product-identity.md`). Engineering local identifiers remain isolated so existing Keychain sessions stay intact.
- **Branding**: Vector mark `docs/branding/miradita-logo.svg`, asset manifest `docs/branding/assets.json`, and prepared icon/brand assets under `docs/branding/prepared/`.
- **Export compliance**: `ITSAppUsesNonExemptEncryption = false` verified across `App/Info.plist`, `App/MiraditaMobile-Info.plist`, and `App/MiraditaMac-Info.plist` via `tools/check-export-compliance.py`.

## 2. App Store Connect & Screenshots

- **Listing & Automation**: `.github/asc-submit.json` wires `docs/release/store-listing.md` (`Subtitle`, `Keywords`, `Copyright`, `Marketing URL`, `Support URL`, `Privacy Policy URL`, tvOS `Description` & `Promotional text`) and `PRIMARY_CATEGORY = UTILITIES` via `.github/workflows/asc-submit.yml`.
- **Screenshots (`docs/app-store/screenshots/`)**: `iphone-6-9`, `ipad-13`, `macos`, and `apple-tv` sets are present and mapped to `APP_IPHONE_67`, `APP_IPAD_PRO_3GEN_129`, `APP_DESKTOP`, and `APP_APPLE_TV`.
- **Reviewer Guide**: `docs/release/reviewer-guide.md` documents demo mode and non-credential reviewer walkthroughs.

## 3. Remaining External Gates

- App Store Review approval/release and physical Apple TV TestFlight installation acceptance remain external App Store Connect / device gates.
