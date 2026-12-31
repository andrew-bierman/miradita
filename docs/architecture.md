# Architecture and provider contract

`Sources/DashboardCore` owns typed provider/client, configuration, persistence, ownership and session contracts. `App` owns native SwiftUI/Swift Charts presentation. Package tests cover core/formatting contracts; native UI and physical acceptance are separate. No web dashboard is embedded.

## Typed composition and capability policy

Dashboard sections, cards, presentation defaults and feature availability are driven from validated `DashboardConfiguration` models and a single `CapabilityPolicy` resolution point (`Sources/DashboardCore/CapabilityPolicy.swift`):

- **Release defaults vs. development overrides:** `CapabilityPolicy.release` enables `[.homepage, .beszel, .healthyDemo]` and ignores launch/environment overrides in Release builds. `CapabilityPolicy.development` enables all capabilities (including `.homarrImport`, `.scenarioGallery`, `.agentActivity`, and `.iCloudSync`) and supports `--release-capabilities` in Debug for production-availability testing. Dependency rules (`.scenarioGallery -> .healthyDemo`, `.agentActivity -> .homepage`) are enforced at policy construction.
- **Opaque configured identities:** `CapabilityPolicy.resolve` and `DashboardCardSnapshotResolver` derive adapter requirements from the actual configured `OperationalSource` contract rather than binding-name conventions alone. Configured sources named `beszel`, `homarr:*`, or `demo:*` remain available under Homepage-enabled policies and take precedence over built-in demo fixtures even before their first snapshot arrives; unconfigured/mismatched legacy or demo bindings retain their `.beszel`, `.homarrImport`, or `.healthyDemo` gates.
- **Preservation over silent drop:** Cards referencing disabled or unknown capabilities remain intact in saved layouts with an explicit availability reason rather than being discarded or silently rebound.

## Data and provider limits

Adapters preserve supported data within explicit payload, pagination, inspection and history bounds. Selection controls presentation, not permission to silently discard retained fields. Typed values distinguish zero, null, unavailable, unsupported and stale/last-good state. Credential-like data is suppressed; arbitrary authenticated strings must not enter diagnostic exports.

Direct Beszel sessions and Homepage requests are separate clients/acceptance paths. Refreshes load at most 60 one-minute Beszel samples for each computer. Detailed metrics loads 12 hours, 24 hours, 7 days or 30 days on demand, from the hub's own averaged records; unimplemented provider surfaces are not implied by chart choices. Homepage customapi/typed Beszel projections require matching configured bindings. Live Homepage settings extraction and full deployed layout/provider fidelity remain open. Native group/service order is not a claim that Homepage web columns, tabs, headers, links or refresh rules have been imported. Live Homarr remains disabled.

## Source authorization

Explicit references bind Basic or bearer credentials to an origin and selected board/proxy endpoints. Config contains references, not passwords/tokens. Session-only credentials stay in memory; Remember uses a non-syncing device Keychain. Transport rejects redirects and does not borrow direct Beszel authentication. HTTP is supported with plaintext transport implications; HTTPS is preferred.

The coordinator handles Remember/Forget, assignment, credential correction, stale-generation rejection and visible cleanup failures. Forget is local deletion, not server revocation. This is not OAuth/SSO/MFA or a browser/session-transfer mechanism. The local Worker is an authenticated synthetic fixture, not an upstream proxy, real deployment compatibility proof or publicly available reviewer service.

## Ownership and native transactions

Source baselines, identity mappings and native overrides are distinct. Unique available identities can match; ordinals or repeated titles must not invent identity. New/unselected inventory is retained within explicit bounds, separately from the active layout's 32-card display limit. Available source grouping, data-only import and reimport retain native choices with explicit conflict/reset/adoption decisions.

Native-only cards survive source updates. Customized removed cards remain visibly unavailable until explicitly removed or rebound. Duplicating a missing-source card retains its unavailable disposition under a new native identity rather than borrowing a source or claiming provenance. Card removal keeps source definitions/credentials/import inventory.

The native layout draft owns move/drop/resize, compatible card add/edit/duplicate/rebind/removal, section membership/order, dashboard title, field selection/labels, appearance and paging. Nested forms return values to that draft; parent Done commits and parent Cancel discards. Confirmed populated-section removal retains cards in an explicit destination; removing the final section can ungroup without deletion. Dashboard title and saved-layout name are separate.

A shared per-card selection model supports statistics, lists, health, gauges and time series. Nil selection follows available source values; explicit empty selection displays no rows. Label-only edits preserve inherited mode. Custom ordering/removal requires explicit custom selection. Unknown/saved-unavailable identities remain represented. Provider-definition changes such as filters, gauge ranges and source paths remain Advanced-only where not expressed by existing typed controls.

Standalone field save captures the target layout/card/source and rejects stale target changes while permitting unrelated card edits to merge. Visible computer metrics is a normal Settings route and preserves existing immediate saves; it is not part of an unrelated open layout draft.

## Persistence and release boundaries

Named layouts and active selection remain device-local. Collection limits remain 16 layouts and an 8 MiB model envelope; tvOS additionally preflights the aggregate preferences domain against a conservative 480 KiB budget before mutation, including mirrors/backups/other settings. Oversized mutations fail visibly and preserve prior bytes rather than dropping evidence. Existing usable layouts remain readable after rejected migration/recovery.

Miradita is the selected product name. Legacy technical asset/project names do not require a product rename. Compiled icon/Top Shelf/parallax acceptance remains pending. Other Apple-platform qualification, full live provider parity, enabled-accessibility/long-running physical checks and distribution remain separate work. iCloud sync is not a launch prerequisite in this scope.

## iCloud sync

Sync is gated by the `iCloudSync` capability, which Release and development builds enable. It is on by default on each device; turning it off under Settings → Version History & Sync is remembered. A device whose board is still the untouched default, with no sources, uploads nothing until it has a change to share, so a new installation cannot compete with data iCloud has not downloaded yet. Local stores stay authoritative, so editing never depends on iCloud or a network.

Only builds signed with the `com.biermancollective.miradita.app` identifier share one key-value store: the `CloudDebug` and `CloudRelease` configurations on tvOS, iOS and macOS, which is what TestFlight ships. `Debug`, `Release`, and the unsigned GitHub archives do not sync with them. Watch and Vision do not sync.

iCloud Keychain sync stays opt-in per device. Sign-ins already saved on a device move to iCloud Keychain the next time they are read after it is turned on.

| Shared | Kept on each device |
| --- | --- |
| Layout names, sections, cards, order, labels, appearance | Active layout |
| Source endpoints, fields and bindings, including private server URLs, in the user's own iCloud account | Columns, visual density and TV screen paging, after a layout first arrives with its shared defaults |
| Credential reference (ID, origin, method) for a newly arriving source | Credential reference for a source already on the device, while its server is unchanged |
| | Import evidence, passwords, tokens, sessions and live telemetry |

`DashboardSyncEngine` merges by stable layout and source ID against the last state both sides saw. iCloud key-value storage keeps only one of two competing writes, so each payload lists the latest write it includes from every device; a device missing from that list merges its changes again. If both sides edited one item, the iCloud version stays and the local version goes to Version History first. An edit outlives a concurrent deletion.

A payload carries the ID of its data set. A different or missing data set pauses sync until the user chooses. Another account's data is never merged, and local data is never uploaded to it, without that choice. Unknown payload versions and unreadable local data stop sync without writing.

The payload and its history share the 1 MB key-value quota. A larger collection reports an error and stays local; supporting the full 8 MiB collection would need a CloudKit transport.

Signed phone/iPad ↔ Apple TV ↔ Mac propagation, reconnect and account isolation still need verification on physical devices.
