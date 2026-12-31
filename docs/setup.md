# Local setup

Use the verified release toolchain, Xcode 26.5 (17F42) with the tvOS 26.5 SDK and Swift 6. The app deployment target remains tvOS 17 or later. CI runs on `macos-26`, selects the installed Xcode 26.5 through `DEVELOPER_DIR` and verifies the compiler build and SDK before testing. Older Xcode versions are not currently verified; Xcode 16.4 reaches a compiler type-checking limit in the layout editor. Other Apple targets are experimental. The generated project is included; edit `project.yml` and regenerate with installed XcodeGen only when needed. Preserve neutral identifiers and omit personal teams/profiles.

## Connections

Open Edit, then Settings. Direct Beszel sign-in accepts an explicit `http://` or `https://` server root with a DNS name, IPv4 or IPv6 address and optional port, such as `https://monitoring.example.com` or `http://hub.example.ts.net:8090/`, account and password. Whitespace, scheme/host case, default ports and one trailing slash normalize to a single origin; credentials, paths, queries and fragments are rejected. The normalized root is saved for restore, so relaunching does not need the password or a launch argument. These examples are not reachable review services. Direct Beszel credentials/sessions are not implicitly reused for Homepage.

For Homepage, save the board endpoint and configured source definitions. Use Source credentials to add HTTP Basic or bearer credentials for an explicit origin and choose the board/proxy endpoints allowed to use them. Origin scope includes scheme, hostname and effective port. Redirects are not followed to move credentials to another endpoint. URLs contain addresses only; enter secrets in the credential editor. Remember uses this device's non-syncing Keychain; otherwise credentials remain session-only. Forget removes the app's credential locally and does not revoke server tokens. Secure-storage/cleanup failures remain visible.

HTTP is supported for self-hosted servers but exposes credentials and measurements in transit; use HTTPS where available. The tvOS app allows explicit HTTP roots; iPhone/iPad/macOS keep local-networking-only transport security, so plain HTTP to a non-local DNS name is blocked with Network -1022 guidance to use HTTPS, a `.local` name or an IP address. All three main apps declare a local network usage description for LAN/mDNS servers. DNS, connection, timeout, TLS and transport-security failures are reported as actionable errors. Only a hub `auth-refresh` 401 ends a saved session; 403/404 and transport failures keep it. Source authorization is not OAuth/SSO/MFA, a device-code broker or a substitute for Homepage's own server-side Beszel credentials.

Provider/source definitions outside the native board-endpoint, credential and field controls remain Advanced JSON. The card Source picker chooses compatible already-configured sources; it does not discover arbitrary integrations or create provider schemas.

## Settings ownership and remote configuration

A single native **Settings** destination owns Connections (Beszel sign-in, Disconnect and forget, Homepage sources, Source & card fields), Appearance & layout (Visible computer metrics, Saved layouts, Edit current layout), Explore (Try the demo), Advanced (Import & configuration, About & privacy), and—in development builds only—iCloud Version History & Sync and Developer testing scenarios. Release builds gate developer-only routes and tools out via `CapabilityPolicy.release`, and `ConfigurationView` hides Homepage configuration and Example board controls whenever `.homepage` or `.healthyDemo` is disabled.

The normal passive dashboard stays free of sign-out, import, demo, and JSON controls, while connection and saved-configuration failure banners retain direct actionable routes (`Sign in again`, `Connection settings`, or `Open Settings`). Remote and keyboard Return navigation advances across Beszel sign-in fields (`Server` -> `Email` -> `Password` -> submit) and source credential fields (`Username` -> `Password`/token -> save), and triggers preview/save from the configuration URL and Homepage board endpoint fields without losing saved settings on cancel, validation failure, or dismissal. Live physical Apple TV keyboard/remote acceptance, VoiceOver/Reduce Motion runtime audits, and signing/distribution remain separate release gates.

## Native customization and save boundaries

In Edit choose Arrange, then select a card for Edit, Duplicate, Remove, Move, size/detail or existing chart controls. Add card uses compatible existing sources. Choose a destination section when the board has sections. A removed imported card is not permission to delete its source or discard retained inventory. Missing-source cards stay unavailable until explicit compatible rebinding; duplication must not invent working provenance.

Grid options contains Dashboard title, Sections, Appearance, columns, text/spacing and paging. The dashboard title is separate from the saved-layout name. Section removal retains cards; populated sections require an explicit destination and final-section removal can ungroup cards.

For statistics/list/health/gauge/time-series cards, Visible values and labels supports follow-all or custom selection, explicit order, label override and reset. Label-only edits in follow-all mode keep future values dynamic. Computer metric groups and host charts have their own controls. These controls do not edit provider-specific filters, gauge ranges or source-path definitions.

Card/section/title/nested field forms update the parent layout draft. Their Update draft action does not persist the layout; parent Done saves and parent Cancel discards. Standalone Source & card fields saves only to its captured named layout, rejecting changed targets. Visible computer metrics is reachable directly from Settings and retains its clearly stated immediate-save behavior.

Saved layouts supports separate device-local boards. Active selection stays local. TestFlight builds sync layouts and sources through iCloud unless sync is turned off under Settings → Version History & Sync; propagation between signed devices is not yet verified.

## Import review

Preview before applying. Data only keeps native arrangement; available source grouping and reimport can use explicit source/native matches and preserve overrides. New/unmatched entries and ambiguous destinations need decisions. Removed customized cards stay visibly missing unless explicitly removed/rebound. Cancel and stale-target errors preserve saved state.

Retained inventory is bounded separately from the active layout's 32 cards. This is not complete Homepage parity: deployed settings extraction, web columns/tabs/headers/refresh semantics and independent live Homepage-Beszel server integration remain open. Do not infer them from direct Beszel success or synthetic fixtures.

## Testing without personal state

Default package fixtures need no account. Use disposable simulator state and the [local Worker](../services/miradita-worker/README.md) for synthetic calls. Preserve personal configurations and sessions. Follow [testing](testing.md) and the local SSD preflight for build outputs/caches/logs/temp files. Final physical acceptance, reviewer access, signing and distribution remain separate gates.
