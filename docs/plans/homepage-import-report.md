# Homepage import diagnostics — issue #4

Preserve the current candidate projection and original API. Add a richer preview result containing the candidate, an ordered backend-neutral report and a transient redacted source document. Report original group/service/widget/mapping locations, outcomes and explicit normalization rather than unsupported counts alone. Unknown nested metadata remains inspectable.

The report is diagnostic, not a second binding engine: it must not silently change accepted/rejected candidate behavior. Existing card/source limits remain explicit import rejection. Tree inspection limits produce an unavailable reason.

Do not persist raw board data. This slice does not modify DashboardConfiguration persistence; report storage across relaunch is deferred. Import-only redaction hides whole auth/header/environment containers, credential-named values and URL-like configuration fields; values remain present as visibly redacted nodes. Preserve source ordering and numeric tokens by transforming SourceDocument's existing tree rather than serializing Foundation dictionaries.

Root integrates preview UI, executes focused tests and independently reviews. No simulator, build or endpoint execution in this lane.

## Integration and verification checkpoint

Native configuration preview now offers Import coverage and redacted original-board inspection. Entries retain typed source paths, explicit outcomes and complete reasons. Opening/closing this nested editor preserves the pending preview; Cancel/new preview discards transient evidence. Only the existing native candidate is saved, so original-board/report persistence remains explicitly unimplemented.

Source review found URL-valued metadata and duplicate JSON key ambiguity, then a boolean-index coercion mismatch. All were fixed with regressions. Full core suite: 268 XCTest tests, 3 intentional skips, zero failures; seven formatter tests passed. Simulator build succeeded. UI preview/persistence acceptance and physical visual evidence remain pending at this checkpoint. No lossless, universal widget, or Homarr-live claim follows from this work.

Runtime follow-up: isolated simulator import preview/inspection/cancel/relaunch passed in 129.801 seconds; nested field discovery/cancel/save/relaunch and per-card removal/restoration passed in 259.784 seconds. Seed fixture configuration in a separate launch, then relaunch without import arguments before editing: repeated root construction can reapply fixture imports and overwrite test edits. Physical normal Release `216ba4c` View/Edit/Settings/detail capture passed in 28.710 seconds; opaque Settings background visually confirmed.
