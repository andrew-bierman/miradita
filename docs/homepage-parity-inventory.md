# Homepage Source-to-UI Parity Inventory

Owner issue: [#4](https://github.com/andrew-bierman/miradita/issues/4) (related: [#2](https://github.com/andrew-bierman/miradita/issues/2) direct Beszel).

## 1. Board & Layout Pipeline (`/api/services`)

| Source Element | Fetch / Decode | Model / Report | Native Presentation & Limits |
| --- | --- | --- | --- |
| Top-level & nested `groups` | `HomepageLayoutInventory.decode` (depth `<= 8`) | `HomepageLayoutProjection.group` + `BoardImportReport` (`.normalized`) | Flat sections in encounter order with `Parent / Leaf` breadcrumbs (`<= 120` chars, else leaf + notice). Empty groups stay in `BoardImportEvidence`, no empty sections. |
| `services` without `widgets` or empty `widgets: []` | `HomepageLayoutInventory` | `BoardImportReport` (`.unsupported`) | Explanatory `unsupported` card; link-only services never infer a data source. Service metadata (`href`, `description`, `icon`) retained in `SourceDocument`. |
| `customapi` widget + `mappings` | `HomepageLayoutInventory` | `DashboardConfiguration.Card` + `BoardImportReport` | Configured `source.fields` selected (`<= 32` per card); freshness keys (`state`/`age`/`timestamp`) translated; unknown mappings counted in card notice; absent `mappings` selects all configured fields. |
| `beszel` widget | `HomepageBeszelBinding.importedFields` | `statistics` card (`homepageBeszel`) | Requires matching `systemId`, version `1`/`2` (or absent), and known `fields` (`systems`, `up` or `name`, `status`, `updated`, `cpu`, `memory`, `disk`, `network`). Malformed/mismatched widgets become `unsupported` cards with reason. |
| Other widget types | `HomepageLayoutInventory` | `BoardImportReport` (`.unsupported`) | Explanatory `unsupported` card; raw widget retained in `SourceDocument`. |
| Board-wide `settings.yaml` (columns, tabs, headers, bookmarks) | Not fetched (single `/api/services` endpoint) | `SourceLayoutBaseline.unsupported` | Not inferred; native layout uses `DashboardLayoutOwnership` (`1–4` columns, `<= 32` native cards). Source inventory itself is uncapped (`testThirtyThreeHTTPItems...`). |

## 2. `customapi` Response Pipeline

- **Retained raw tree (`SourceDocument`)**: Up to `256 KiB`, `32` nested containers, `10,000` values; preserves encounter order, exact numeric tokens, `null`/`false`/`0`, and rejects ambiguous duplicate object keys (`BoardImportPreviewError.ambiguousObjectKeys`). Credential-named keys are redacted before retention and blocked from scalar projection.
- **Configured projection (`OperationalSnapshots.decode`)**: Resolves `SourceFieldPath` (flat keys, nested objects, array indices) into `statistics`, `list`, `health`, `gauges`, or `timeSeries`. Non-finite or precision-losing numbers, `null`, and container values become `.missing` with per-field `fieldNotices` directing the user to `Source data`.
- **Native detail**: Every `WidgetSnapshot` carries `sourceDocument` for hierarchical `Source data` navigation; failed refreshes retain last-good measurements via `FailureValuePolicy.retainLastSuccessful` while keeping `WidgetFailedResponse` separate.

## 3. Homepage `beszel` Widget (`/api/services/proxy?...&endpoint=systems`)

- **Route**: Uses Homepage's server-side proxy (`group`, `service`, `index`, `endpoint=systems`); authentication stays on Homepage and never falls back to direct `BeszelClient` (`#2`).
- **Decoded fields**:
  - Overview (`systemID == nil`): `systems` (`totalItems`), `up` (`up/totalItems`), `sampledAt` (earliest `updated`). Rejects `totalPages > 1` with explicit bounded-page reason.
  - Selected system (`systemID != nil`, matches `id` or `name` unambiguously): `name`, `status`, `updated`, `cpu` (`info.cpu`), `memory` (`info.mp`), `disk` (`info.dp`), `network` (`info.bb` bytes/s, falling back to v1 `info.b` MiB/s × `1_048_576`).
- **Extra fields**: Unprojected `system` / `info` fields (e.g. `host`, `port`, `info.k`, `info.u`, custom keys) remain inspectable in `SourceDocument`.

## 4. Remaining External / Manual Gates

- Live authorized Homepage board + physical Apple TV evidence capture (with sanitized receipts) remains an external device/operator gate.
