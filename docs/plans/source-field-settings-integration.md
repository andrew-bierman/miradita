# Source and card field Settings integration — issue #4

This small integration uses the existing source editor and stores. It is embedded in the parent's native NavigationStack; it does not create another navigation root or a new persistence layer.

## Boundaries

- Capture an OperationalSource when opening its editor. Save calls saveFields(expectedSource:fields:); failed saves leave the editor draft intact and show a sanitized alert. Cancel does not write.
- Each card has a separate ordered field-key draft. Nil means all configured fields. Explicit saved unknown keys stay visible until removal. Native per-field actions move earlier/later or remove, avoiding drag-only TV interactions.
- Capture the original card and source. Immediately before save compare with the current shared stores; reject changed/removed targets. Merge only the selected card's fieldKeys and label entries into the current dashboard, then validate and apply.
- Explicit deselection removes only that field's label override. All-fields mode preserves existing label metadata; retained selections preserve labels.
- Existing or current ConfigurationStore errors prevent this editor from overwriting saved data. This is a shared-store guard, not cross-process persistence coordination: ConfigurationStore does not expose a persisted compare-and-save operation.
- Source edits never rewrite card selections. SourceFieldsEditor retains typed-provider/presentation limitations. This card editor currently enables ordering for statistics and list renderers only and explains unsupported card types.

## Verification handoff

Source-only implementation; no runtime/build executed in this lane. Parent owns project inclusion, Settings navigation entry, independent review and verification. Exercise source field addition/save/reopen; failed stale source save preserving draft; card explicit ordering/unavailable key removal/all-fields reset; canceled drafts; stale card/source rejection; unrelated card changes preserved; retained/removed labels; known malformed-store error protection; remote focus/back navigation.
