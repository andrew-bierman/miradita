# Dashboard Customization & Persistence

Owner issue: [#12](https://github.com/andrew-bierman/miradita/issues/12) (related: [#3](https://github.com/andrew-bierman/miradita/issues/3) layout ownership, [#6](https://github.com/andrew-bierman/miradita/issues/6) View/Edit modes, [#7](https://github.com/andrew-bierman/miradita/issues/7) Settings).

## 1. Native Controls vs Advanced JSON

| Surface | Native Controls (`Edit` / `Arrange` / `Settings`) | Advanced JSON Only |
| --- | --- | --- |
| **Board** | Title (`DashboardTitleEditor`), Columns (`1–4`), Visual density (`compact`/`standard`/`comfortable`), Screen paging, Appearance (`background`/`accent`), Named saved layouts (`SavedLayoutsView`). | Raw multi-layout JSON import/export. |
| **Sections** | Add, rename, reorder, remove sections (`DashboardSectionsEditor` / `DashboardSectionEditor`), move cards between sections. | — |
| **Cards** | Add, rename, resize (`small`/`medium`/`large`/`wide`/`tall`), reorder, remove with confirmation (`DashboardLayoutEditor` / `DashboardCardEditor`). | Custom arbitrary `binding` JSON authoring outside configured sources. |
| **Metrics & Fields** | Host metric visibility (`HostMetricVisibilityView`), per-card field selection & custom labels (`CardFieldSelectionEditor` / `CardFieldLabelEditor`), chart metric/range selection (`DashboardChartEditor`). | Raw `SourceDocument` inspection is read-only. |

## 2. Persistence & Safety Guarantees

- **Transactional draft (`DashboardLayoutDraft`)**: `DashboardLayoutEditor` edits an isolated draft; only **Done** persists to `ConfigurationStore` (`UserDefaults`), while **Cancel** discards uncommitted edits.
- **Invalid config protection (`CustomizationPersistenceTests`)**: Malformed or out-of-range JSON (`version != 1`, `columns > 4`, invalid density/size) is rejected with an explicit error and preserves prior saved `ConfigurationStore` bytes.
- **Section override retention (`DashboardLayoutReconciliation`)**: Explicitly renamed native sections (e.g. `Monitoring`) keep their native title across Homepage reimports and relaunch, while unchanged inherited titles track upstream updates.
- **Disabled capability preservation**: Disabling optional capabilities in `CapabilityPolicy` hides gated surfaces without stripping saved cards/fields from persisted configuration.

## 3. Remaining External / Device Gates

- Normal Release physical Apple TV acceptance and remaining E2E driver maintenance stay open on `#12`.
