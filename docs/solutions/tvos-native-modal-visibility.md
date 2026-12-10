# Native tvOS editors need visual acceptance as well as navigation tests

Observed on Apple TV 4K, tvOS 26.6, normal Release source `89dfb90`.

A full-screen native Settings flow passed remote navigation, three editor routes, repeated refresh, host history/back, and saved-session relaunch. The fresh screenshot still showed Settings text over the dashboard. tvOS List/navigation content did not supply an opaque full-screen backdrop. A passing existence/focus assertion does not prove that two presentation layers are visually separated.

The small fix gives the shared TV editor presentation an opaque black/white background selected by the environment color scheme, extending through safe areas. Other platforms retain native sheet behavior. Keep the native navigation hierarchy, focus engine and controls; do not solve this with a second overlay or focus timer.

Regression evidence should include the real-device screenshot of Settings after its transition settles, plus remote Done/back and clean View. Never infer visual acceptance from a static source review or a passing navigation test. Record screenshot and functional evidence separately, with the installed source revision and binary hash.

The preceding cramped default-sheet defect had a different cause: a narrow TV sheet clipped large heading/description content and placed controls outside the usable viewport. Full-screen TV editing fixed reachability; an explicit backdrop fixes compositing. Neither change should touch credential or configuration persistence.
