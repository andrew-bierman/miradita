# Native TV presentation — issues #6, #7, #16

## Approved scope

Keep configured idle View content-only. Menu enters Edit; native toolbar Settings and Done provide explicit navigation. Settings owns administration. Remove custom overlay layouts, focus sections and inactivity timers. Preserve layout, source and session storage. Other Apple platforms remain fast follows.

## Reproduction and focused fix

The physical source editor could not reach Close with directional input. It stayed open for35seconds without input across polling, so a polling-dismiss cause was not established. A disposable simulator reproduced the failure. A synthetic screenshot showed the source editor in a narrow default TV sheet with truncated title and description rows filling the viewport; controls were below the visible area. This is a visible presentation defect, not only an accessibility assertion.

Use native fullScreenCover for TV editing, native sheets elsewhere, and native Form sections for Sources. Route Menu at the root NavigationStack only while dashboard content is visible and neither Settings nor Connection is presented. Native toolbar items live outside the content command scope. Preserve native destination back behavior.

Nested full-screen editors can make ConfigurationView disappear. Initialize drafts once, skip cleanup while a nested editor is active, and refresh a JSON draft after metric editing only if it matched the saved layout before opening that editor. Preserve unsaved draft, URL and preview. No persistence identity, credential or transport changes.

## Verification

- Earlier native simulator run: Settings/Done16.227s; explicit Menu exit22.301s; Source Close/reopen/back54.644s; relaunch10.466s passed. One stale setup-title assertion failed and was corrected.
- Final targeted simulator rerun: Settings/Done16.138s and empty setup21.586s passed.
- Source review identified and resolved missing non-TV entry, standalone sheet navigation, and nested-editor cleanup.
- Physical normal Release saved-session, two live hosts/history, source/layout/advanced routes, refresh stability and process relaunch must be rerun on this candidate.
- Fresh physical View/Edit/Settings/detail captures required. Full field-editor save/cancel/persistence and nested import-preview preservation remain separate acceptance gates; compilation alone does not close them.
