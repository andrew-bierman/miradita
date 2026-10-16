# Architecture and provider contract

Miradita is a native SwiftUI/Swift Charts client. `Sources/DashboardCore` owns provider clients, typed configuration, persistence/session contracts, metrics and fixtures. `App` owns presentation. `Tests` validates model and client behavior; `UITests` exercises user flows. No web dashboard is embedded.

## Data before presentation

Adapters fetch supported relevant data within explicit payload, pagination and history bounds. Shared contracts preserve known semantic types, units and availability; unknown safe fields need forward-compatible inspection. Null, unavailable, unsupported and zero are different states. Field selection must not trim the underlying available response merely because a compact card shows a subset.

Persisted configuration should choose visible fields, charts, density and layout. The source inspector currently preserves access to nested response data and explains unavailable content; it is not a completed field-customization UI. Typed descriptors and dynamic selection remain active work in [#4](https://github.com/andrew-bierman/miradita/issues/4) and [#12](https://github.com/andrew-bierman/miradita/issues/12).

Last-good measurements and failed responses are separately represented. Credential-like fields are suppressed; this is not permission to render arbitrary authenticated responses or expose secrets in diagnostics. Provider data remains subject to explicit security review.

## Provider boundaries

Direct Beszel authentication/host/history paths and Homepage-proxied widgets are independent contracts. One passing path does not prove the other. Homepage is the first dashboard integration targeted for source-to-UI parity; source inventory, grouping/order, widget bindings and missing fields require explicit acceptance. Homarr is import-only/experimental, not a second completed live backend.

Renderer fixtures demonstrate statistics, lists, health, gauges and time series. They are synthetic renderer coverage, not evidence of live integration support. Feature availability, source health/authentication and user presentation preferences must remain distinct.

## UI and persistence direction

Idle View should contain calm content; Edit owns layout controls; Settings owns connections, manual refresh, imports and noncritical options. The new navigation is under acceptance. Named layouts and optional iCloud configuration sync are planned, with device-specific active selection and no implicit credential sync. Do not infer these features ship from this architecture description.
