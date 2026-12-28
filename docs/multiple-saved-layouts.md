# Multiple Saved Layouts (Everyday & Kitchen Sink)

Owner issue: [#21](https://github.com/andrew-bierman/miradita/issues/21) (related: [#3](https://github.com/andrew-bierman/miradita/issues/3) typed config, [#12](https://github.com/andrew-bierman/miradita/issues/12) customization, [#20](https://github.com/andrew-bierman/miradita/issues/20) iCloud sync).

## 1. Model & Lifecycle (`DashboardLayoutCollection`, `NamedDashboardLayout`, `ConfigurationStore`)

- **Versioned collection**: `ConfigurationStore` persists `DashboardLayoutCollection` (`collectionStorageKey`, up to 16 named layouts) with stable `UUID`/string IDs and a separate device-local `activeLayoutStorageKey` so switching layouts on one device never hijacks another device's active display.
- **Lossless migration**: Existing single-board `storageKey` configurations migrate into a named layout while retaining `legacyBackupStorageKey`.
- **Native management (`SavedLayoutsView` in Settings)**: Create from `DashboardLayoutPreset` (including `.kitchenSink`), duplicate, rename, select, and delete with confirmation; deleting the active layout selects a valid remaining layout.
- **Isolation**: Editing, resizing, or reordering cards in `Kitchen Sink` (or any test layout) writes only to that layout's `DashboardConfiguration` and never mutates the Everyday layout. `applyCardFields` also checks `expectedLayoutID` to reject stale cross-layout writes.
- **Shared source IDs**: Layouts reference `OperationalSource.id` and `SourceAuthorizationReference.id` by stable ID; credentials remain in device-local Keychain (`KeychainSourceCredentialStore`) and are never duplicated in layout JSON.

## 2. Remaining External / Follow-on Gates

- Physical Apple TV navigation/capture of distinct Everyday and Kitchen Sink boards, fixing the small grouped Computers card overlap in Edit, and cross-device iCloud sync (`#20`) remain open on `#21`.
