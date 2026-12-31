# Session Security & Persistence Boundaries

Owner issue: [#9](https://github.com/andrew-bierman/miradita/issues/9).

## 1. Credential Storage & Keychain Policy

- **Beszel session tokens (`KeychainSessionTokenStore`)**: Stored in app-private Keychain defaults:
  `kSecAttrSynchronizable = false`, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, and no shared
  `kSecAttrAccessGroup` (Data Protection Keychain on macOS). The selected-identity pointer is written
  only after the credential write succeeds. `delete(_:)` removes a known account even with a corrupt
  selection, and explicit `deleteAll()` purges unselected or partially written sessions as well.
  iCloud Keychain sync is an opt-in: `DashboardSyncPolicy.keychainSyncEnabled` requires the
  `.iCloudSync` capability and the stored preference. Synchronizing items use
  `kSecAttrAccessibleWhenUnlocked`. Turning it on moves a device's existing sign-ins into the
  synchronizable items when they are next read; forgetting then removes both kinds.
- **Source credentials (`KeychainSourceCredentialStore`)**: Stored separately from Beszel sign-in,
  keyed by the opaque `SourceAuthorizationReference.id` (`basic` / `bearer`). Decoding verifies the
  full stored reference equals the requested reference, so a forged reference with the same UUID but a
  different origin fails closed with `.secureStorage`. `DeploymentConfiguration` / `UserDefaults`
  stores only the opaque `UUID`, normalized `origin`, and `method`; forgetting one reference deletes
  only that record and leaves other servers' credentials intact.
- **Session lifecycle**: Normal sign-in persists the server/account identity, relaunch restore uses
  the saved token for `auth-refresh`, explicit forget clears the Keychain records and session state,
  the next launch makes no network request, and re-login stores a rotated token. Personal dashboard
  layouts and deployment configuration are untouched by sign-in, restore, sign-out/forget, and source
  credential save/forget flows.

## 2. Transport, Origin & Redirect Isolation

- **Origin binding (`SourceAuthorizationReference`)**: Rejects URLs with embedded `user:password` or
  control/whitespace characters, normalizes default ports, and throws `.originMismatch` if an endpoint's
  origin differs from its authorization reference. The authorization service never sends one server's
  credentials to another server.
- **Ephemeral HTTP sessions (`OperationalClient`, `BeszelClient`)**: Use `URLSessionConfiguration.ephemeral`
  with `urlCache = nil`, `httpCookieStorage = nil`, `urlCredentialStorage = nil`,
  `httpShouldSetCookies = false`, and redirect delegates that block HTTP redirects
  (`ProductionRedirectTests` on macOS/DEBUG).

## 3. Launch Arguments, Errors, Logs & Exported Configuration

- **Launch arguments are DEBUG-only and credential-free**: `--private-beszel-origin` rejects embedded
  credentials and duplicate occurrences; `--deployment-json` rejects endpoints with embedded
  credentials and canonical persistence drops unknown credential keys; `--dashboard-json` persists only
  the canonical schema and drops unknown keys. Release builds ignore these launch-argument overrides.
- **No secret exposure in errors or descriptions**: `SessionCredential` and `SourceCredential` are not
  `Codable`, redact `description` / `debugDescription` / reflection, and `DashboardError`,
  `KeychainSessionStoreError`, `SourceAuthorizationError`, and `ConfigurationError` descriptions are
  fixed strings that never echo credentials, tokens, or server response bodies.
- **No app logging of secrets**: The app and `DashboardCore` sources contain no `print`, `debugPrint`,
  `dump`, `NSLog`, `os_log`, `Logger`, or `OSLog` calls.
- **Persistence and export are credential-free**: `DeploymentConfiguration`, `DashboardConfiguration`
  import evidence via `SourceDocument.isCredentialKey` / `redactedForBoardInspection`, `UserDefaults`
  payloads, and `DashboardSyncPayload` contain only opaque authorization reference IDs and redacted
  evidence—never source secrets, bearer tokens, or passwords.

## 4. Regression Coverage

`Tests/DashboardCoreTests/SessionSecurityBoundaryTests.swift` covers:

- Normal sign-in, device-local Keychain restore, explicit forget with no follow-up request, and
  re-login token rotation (`testNormalSignInRestoreForgetAndReLoginUseDeviceLocalKeychain`).
- Strict per-origin, per-reference source credential isolation and isolated forget
  (`testSourceCredentialsAreIsolatedAcrossServersAndForgetOnlyOneReference`).
- Authentication failures, error descriptions/reflection, and rejected credential-bearing inputs
  (`testAuthenticationFailuresAndErrorDescriptionsNeverEchoSyntheticSecrets`).
- Personal layout and source configuration byte preservation across session and credential flows
  (`testPersonalConfigurationSurvivesSignInRestoreSignOutAndSourceForget`).
- Deployment/dashboard/sync export, board evidence redaction, and `UserDefaults` scanning
  (`testPersistedExportedAndSyncedConfigurationNeverContainsSecrets`).
- Origin normalization/isolation and deployment/board redaction
  (`testAuthorizationReferenceRejectsEmbeddedCredentialsAndEnforcesOriginIsolation`,
  `testDeploymentPersistenceAndBoardRedactionNeverExposeSecrets`).
- DEBUG launch-argument rejection/drop behavior (`testLaunchArgumentsRejectOrDropCredentialValues`).

Supporting suites cover Keychain policy/failures and real synthetic Security round trips
(`KeychainSessionTokenStoreTests`, `KeychainSourceCredentialStoreTests`), session renewal/restore
failure handling (`BeszelSessionTests`), and source connection rollback boundaries
(`SourceConnectionCoordinatorTests`).

Local non-Swift verification commands:

```sh
python3 -m unittest tools/tests/test_native_swiftui.py tools/tests/test_duo_adaptive_layout.py tools/tests/test_plist_verifiers.py
git diff --check
```

## 5. Remaining External / Device Gates

- Automated tests exercise injected Keychain and HTTP fakes plus the synthetic Security round-trip test;
  they do not prove physical tvOS Keychain behavior or operator signing/entitlements.
- Live device verification of normal authentication, restore, explicit forget, re-login, and preserved
  personal configuration on a physical Apple TV remains an external/operator gate. Record sanitized
  results and keep authenticated capture bundles private per the release checklist.
