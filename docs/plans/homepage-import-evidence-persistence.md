# Persist original Homepage import evidence — issue #4

## Agreed contract

Retain bounded, redacted original board data and ordered import outcomes alongside the native candidate. Unknown safe string/numeric/boolean/null data and object/array order remain preserved. Existing layouts and sources are unchanged until the user applies a preview. The original import evidence describes the import at that time, not parity with later edited cards or current remote data.

Use the existing import-inspection redactor, including credential/header/auth/environment containers and URL-shaped values. This is heuristic, not proof that arbitrary unmarked text is credential-free. Do not introduce blanket omission of unfamiliar strings.

## Implementation

Add versioned Codable BoardImportEvidence with an ordered typed node encoding (numeric tokens remain strings), source-document unavailable reason, ordered path/outcome/reason entries and original candidate card IDs. Add optional importEvidence to DashboardConfiguration with nil default. Old version-1 configurations decode unchanged and loading never writes migration bytes. Existing ordinary value-copy mutations preserve evidence automatically. Unknown evidence versions or malformed restored envelopes reject atomically rather than silently discarding evidence.

Attach evidence only to the rich Homepage preview candidate; keep the original candidate-only importer behavior unchanged. Parent owns Settings access to saved evidence and preview wording. No App edits in this unit.

Budgets: keep 256 KiB for the canonical native configuration without evidence and all existing network payload limits. Bound evidence independently to 256 KiB; local persisted envelope accepts 512 KiB plus bounded JSON key overhead. Remote configuration downloads remain limited to 256 KiB and do not promise downloading a maximal local envelope. If full evidence cannot fit its own budget, store an explicit unavailable receipt instead of a partial tree. Candidate validity must not be lost solely because evidence expands while encoded.

## Verification and ownership

Parent owns authoritative builds/tests/devices/commits. Tests are authored before production changes, and parent runs targeted red first. Cover old saved bytes, safe unknown values and numeric/order preservation, redaction, ordinary edits preserving original evidence, actual overflow receipt, invalid version/data rejection, and separately bounded base versus combined local envelope. Root independently reviews and integrates UI. No public/server/account changes.
