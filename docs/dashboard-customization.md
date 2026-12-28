# Dashboard Customization & Persistence

Owner issue: [#12](https://github.com/andrew-bierman/miradita/issues/12) (related: [#3](https://github.com/andrew-bierman/miradita/issues/3) layout ownership, [#6](https://github.com/andrew-bierman/miradita/issues/6) View/Edit modes, [#7](https://github.com/andrew-bierman/miradita/issues/7) Settings).

## 1. Native Controls vs Advanced JSON

| Surface | Native Controls (`Edit` / `Arrange` / `Settings`) | Advanced JSON Only |
| --- | --- | --- |
| **Board** | Title (`DashboardTitleEditor`), Columns (`1–4`), Visual density (`compact`/`standard`/`comfortable`), Screen paging, Appearance (`background`/`accent`), Named saved layouts (`SavedLayoutsView`). | Raw multi-layout JSON import/export. |
| **Sections** | Add, rename, reorder, remove sections (`DashboardSectionsEditor` / `DashboardSectionEditor`), move cards between sections. | — |
| **Cards** | Add, rename, resize (`Original size`, `Small`, `Medium wide`, `Large`; stored as `small`/`medium`/`large`), reorder, remove with confirmation (`DashboardLayoutEditor` / `DashboardCardEditor`). | Custom arbitrary `binding` JSON authoring outside configured sources. |
| **Metrics & Fields** | Host metric visibility (`HostMetricVisibilityView`), per-card field selection & custom labels (`CardFieldSelectionEditor` / `CardFieldLabelEditor`), chart metric/range selection (`DashboardChartEditor`). | Raw `SourceDocument` inspection is read-only. |

## 2. Persistence & Safety Guarantees

- **Native-first common operations**: Title, columns, visual density, screen paging, appearance, sections, card add/remove/reorder/size, host metric visibility, field selection/labels and chart metric/style are edited natively in Edit or Settings. JSON remains for raw multi-layout import/export and arbitrary bindings not exposed by configured-source pickers.
- **Transactional draft (`DashboardLayoutDraft`)**: `DashboardLayoutEditor` edits an isolated draft; only **Done** persists to `ConfigurationStore` (`UserDefaults`), while **Cancel** discards uncommitted edits.
- **Reload and relaunch retention (`CustomizationPersistenceTests`)**: Card order, section order/membership, columns, density, appearance, paging, sizes, chart selections, host metric visibility, source bindings and field labels survive collection reload and fresh-store relaunch without rewriting stored bytes.
- **Invalid config protection**: Malformed or out-of-range JSON (`version != 1`, `columns > 4`, invalid density, missing section cards) is rejected with an explicit error and preserves prior saved `ConfigurationStore` bytes.
- **Source update safety (`DashboardLayoutReconciliation`, `DashboardLayoutResolver`, `ConfigurationStore.applyImport`)**: Unavailable sources preserve the previous baseline and layout; stale preview, source-generation or authorization-revision confirmations, and structurally invalid ownership candidates are rejected before any write. Native presentation overrides (title, binding/fields/labels, size, density, section names) are retained across source reimports that rename or move source items.
- **Destructive actions and reset boundaries**: Card, section and named-layout removal require explicit confirmation. Reset/example-board replacement routes through the import confirmation and replaces only the active saved layout after confirmation; a stale confirmation leaves newer customization and other saved layouts intact. Appearance reset clears only background, accent and visual density.
- **Disabled capability preservation**: Disabling optional capabilities in `CapabilityPolicy` hides gated surfaces without stripping saved cards/fields from persisted configuration; blocked Homarr import and Kitchen Sink creation return explicit errors and leave saved bytes unchanged.
- **Section override retention**: Explicitly renamed native sections (e.g. `Monitoring`) keep their native title across Homepage reimports and relaunch, while unchanged inherited titles track upstream updates.

## 3. Not Yet Implemented / Remaining Gates

- **In-place grid editing**: The live draft grid supports remote directional move/drop/cancel, card detail actions, explicit size controls and Save/Cancel. iOS-widget-style wiggle motion was intentionally removed (static selection/focus border); touch drag/drop fast-follow, on-grid gesture resize handles, enabled VoiceOver/Reduce Motion runtime audits and physical remote acceptance remain gates.
- **Source reconciliation scope**: `DashboardCore` preview/reconciliation covers source baseline mapping, conflict detection and native override retention, but a full Homepage source-baseline/native-override flow (write-back, deployed settings extraction, automatic reconciliation without explicit preview approval, and arbitrary provider-specific binding/filter authoring) is not implemented.
- **External verification gates**: Swift unit tests require Xcode 26.5 / Swift 6 (`docs/setup.md`). Physical Apple TV acceptance, live Homepage/Beszel integration, representative rendered screenshot review, and remaining E2E driver maintenance stay open on `#12` / `#3` / `#6` / `#7`; named-layout cloud sync remains disabled in Release.
