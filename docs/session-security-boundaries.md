# Session Security & Persistence Boundaries

Owner issue: [#9](https://github.com/andrew-bierman/miradita/issues/9).

## 1. Credential Storage & Keychain Policy

- **Beszel session tokens (`KeychainSessionTokenStore`)**: Stored in device-local Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `kSecAttrSynchronizable = false` by default, no shared access group; Data Protection Keychain on macOS). Explicit forget (`delete` / `deleteAll`) removes the selected account and clears session state without affecting unrelated servers.
- **Source credentials (`KeychainSourceCredentialStore`)**: Stored separately per `SourceAuthorizationReference.id` (`basic` / `bearer`) in device-local Keychain; `DeploymentConfiguration` / `UserDefaults` stores only the opaque `UUID`, normalized `origin`, and `method`.
- **No credential leakage**: Credentials are never passed in `argv`, persisted in `UserDefaults`, retained in `SourceDocument` (redacted via `SourceDocument.isCredentialKey` and `redactedForBoardInspection`), or logged.

## 2. Transport, Origin & Redirect Isolation

- **Origin binding (`SourceAuthorizationReference`)**: Rejects URLs with embedded `user:password` or control/whitespace characters, normalizes default ports, and throws `.originMismatch` if an endpoint's origin differs from its authorization reference.
- **Ephemeral HTTP sessions (`OperationalClient`, `BeszelClient`)**: Uses `URLSessionConfiguration.ephemeral` with `urlCache = nil`, `httpCookieStorage = nil`, `urlCredentialStorage = nil`, `httpShouldSetCookies = false`, and redirect delegates that block HTTP redirects (`ProductionRedirectTests`).

## 3. Persistence & Storage Budgets

- **`UserDefaultsStorageBudget`**: Enforces bounded `UserDefaults` payloads for `ConfigurationStore` and `DeploymentStore`, preserving personal layouts across updates/relaunch and never writing partial state on budget overflow.

## 4. Remaining External / Device Gates

- Live device verification of normal authentication, restore, explicit forget, and re-login on physical Apple TV (preserving personal configuration) remains an external/operator gate.
