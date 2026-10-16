# Keep import evidence separate from the current layout

Homepage board import maps a rich source document into a smaller native presentation. Retaining only the selected cards made unknown configuration and group ancestry disappear after preview. Treat the native layout and the source snapshot as separate facts: optional versioned `BoardImportEvidence` travels with the configuration, while ordinary layout edits preserve it unchanged. Settings explicitly labels its outcomes as import-time evidence, not current source parity.

The snapshot uses an ordered typed tree so object order, array positions, exact numeric tokens, nulls and redactions survive a Codable round trip. Known credential/transport keys and URL-shaped strings are redacted before storage and validated again on restore. This is a heuristic boundary, not a claim that arbitrary unmarked text cannot contain secrets.

Layout and evidence have independent 256 KiB budgets. The local envelope allows their combination; network downloads retain their existing bound. Typed or pretty-printed expansion produces an explicit unavailable-evidence receipt rather than silently truncating values or rejecting an otherwise valid layout. The store decodes canonical saved bytes back into its in-memory state so the visible receipt matches the next launch.

Legacy configurations decode with no evidence and are not rewritten on load. Native section breadcrumbs preserve group ancestry where a valid title fits; a valid child survives a blank/overlength nonrendering parent by displaying its leaf and retaining an exact positional source path. Paths belong to the original snapshot, never a later reordered response.

A large-string regression fixture exposed an existing pathological URL regex: an unanchored variable-length scheme match repeatedly scanned a 190 KiB non-URL string. A stack sample located the stall in redaction. A cheap delimiter check removes that scan; protocol-relative URL checks remain bounded to strings containing `//`.

These changes preserve inspectable evidence, not every Homepage web behavior. Columns, styling, weights, display and scheduling need their own explicit provider/layout acceptance. HTTP success also does not override domain authentication-required or null data.
