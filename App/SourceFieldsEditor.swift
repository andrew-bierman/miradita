import SwiftUI

/// Parent presents this in a navigation stack and owns persistence and dismissal.
struct SourceFieldsEditor: View {
    let source: OperationalSource
    let document: SourceDocument?
    let onSave: ([OperationalField]) -> Void
    let onCancel: () -> Void
    @State private var fields: [OperationalField]
    @State private var showingPicker = false
    @State private var notice: String?

    init(source: OperationalSource, document: SourceDocument?,
         onSave: @escaping ([OperationalField]) -> Void, onCancel: @escaping () -> Void) {
        self.source = source
        self.document = document
        self.onSave = onSave
        self.onCancel = onCancel
        _fields = State(initialValue: source.fields)
    }
    private var supported: Bool {
        source.homepageBeszel == nil && source.activity == nil
            && (source.presentation == .statistics || source.presentation == .list)
    }
    private var validationNotice: String? {
        guard !fields.isEmpty else { return "Keep at least one field before saving." }
        guard fields.count <= 32 else { return "This source supports at most 32 selected fields. Remove a field before adding another." }
        guard fields.allSatisfy({ $0.label.count <= 120 && $0.unit.count <= 80 }) else {
            return "Labels must be 120 characters or fewer; units must be 80 characters or fewer."
        }
        var candidate = source
        candidate.fields = fields
        guard (try? candidate.validated()) != nil else { return "The source configuration is invalid. No changes have been saved." }
        return nil
    }
    var body: some View {
        List {
            Section(source.title) {
                Text("Changes stay in this draft until you choose Save fields.")
                if !supported {
                    Text("This editor supports custom-API statistics and lists. Other presentations and typed providers require their own field and formatting settings.")
                }
            }
            if supported {
                #if !os(tvOS)
                validationSection
                #endif
                Section("Selected fields") {
                    ForEach(fields, id: \.key) { field in
                        NavigationLink {
                            SourceFieldDraftDetail(field: field, document: document, onApply: { updated in
                                if let index = fields.firstIndex(where: { $0.key == field.key }) { fields[index] = updated }
                                notice = nil
                            }, onRemove: {
                                fields.removeAll { $0.key == field.key }
                                notice = nil
                            })
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(field.label.isEmpty ? field.key : field.label)
                                Text("\(field.kind.rawValue)\(field.unit.isEmpty ? "" : " • " + field.unit)").font(.caption)
                            }
                        }
                    }
                    if fields.isEmpty { Text("No fields selected. Add one before saving.") }
                    Button("Add available field") { notice = nil; showingPicker = true }
                        .disabled(document?.root == nil || fields.count >= 32)
                        .accessibilityIdentifier("source-fields-add")
                    if document?.root == nil {
                        Text(document?.unavailableReason ?? "No retained source response is available. Refresh the source to discover fields.")
                    }
                }
                if let notice { Section("Selection") { Text(notice) } }
                #if os(tvOS)
                validationSection
                saveButton
                #endif
            }
            #if os(tvOS)
            cancelButton
            #endif
        }
        .editorTitle(String(localized: "Source fields"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { cancelButton }
            if supported {
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        }
        #endif
        .editorPresentation(isPresented: $showingPicker) {
            NavigationStack {
                if let document {
                    SourceFieldPicker(catalog: SourceFieldCatalog(document: document)) { descriptor in
                        add(descriptor)
                        showingPicker = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { showingPicker = false } label: {
                                EditorBarLabel("Cancel", systemImage: "xmark")
                            }
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder private var validationSection: some View {
        if let validationNotice { Section("Before saving") { Text(validationNotice) } }
    }
    private var saveButton: some View {
        Button {
            guard supported, validationNotice == nil else { return }
            onSave(fields)
        } label: {
            EditorBarLabel("Save fields", systemImage: "checkmark")
        }
        .disabled(validationNotice != nil)
        .accessibilityIdentifier("source-fields-save")
    }
    private var cancelButton: some View {
        Button { onCancel() } label: {
            EditorBarLabel("Cancel", systemImage: "xmark")
        }
        .accessibilityIdentifier("source-fields-cancel")
    }
    private func add(_ descriptor: SourceFieldDescriptor) {
        guard supported, descriptor.isSelectable, let path = descriptor.path, fields.count < 32 else { return }
        if let existing = fields.first(where: { field in
            (field.path ?? (try? SourceFieldPath(components: [.key(field.key)]))) == path
        }) {
            notice = "This path is already selected as \(existing.label.isEmpty ? existing.key : existing.label). Open that field to edit it."
            return
        }
        let kind: OperationalField.Kind
        switch descriptor.type {
        case .string: kind = .text
        case .number: kind = .number
        case .boolean: kind = .boolean
        default: return
        }
        let label = descriptor.name.isEmpty || descriptor.name.count > 120 ? "Selected field" : descriptor.name
        fields.append(.init(key: "field-" + UUID().uuidString.lowercased(), label: label, kind: kind, path: path))
        notice = "Field added to this draft. Open it to choose a label or unit, then Save fields."
    }
}

private struct SourceFieldDraftDetail: View {
    let document: SourceDocument?
    let onApply: (OperationalField) -> Void
    let onRemove: () -> Void
    @State private var field: OperationalField
    @Environment(\.dismiss) private var dismiss

    init(field: OperationalField, document: SourceDocument?,
         onApply: @escaping (OperationalField) -> Void, onRemove: @escaping () -> Void) {
        self.document = document; self.onApply = onApply; self.onRemove = onRemove
        _field = State(initialValue: field)
    }
    private var path: SourceFieldPath? { field.path ?? (try? SourceFieldPath(components: [.key(field.key)])) }
    private var valueNotice: String {
        guard let document, let path else { return "No source response is available for this field." }
        switch path.resolve(in: document) {
        case .value(let value):
            switch value {
            case .null: return "The source currently reports null. The saved selection is preserved."
            case .redacted: return "This field is redacted and cannot be displayed."
            default: return "Current source type: \(value.typeName). Configured type: \(field.kind.rawValue)."
            }
        case .unavailable(let reason):
            switch reason {
            case .missing: return "This path is absent from the current response. The saved selection is preserved."
            case .typeMismatch: return "A container on this path changed type. The saved selection is preserved."
            case .ambiguous: return "Duplicate object keys make this path ambiguous."
            case .redacted: return "Credential-named fields cannot be displayed."
            case .documentUnavailable: return "The source document is unavailable. The saved selection is preserved."
            }
        }
    }
    var body: some View {
        List {
            Section("Selected source field") {
                if let path { Text(path.displayPath).font(.caption).fixedSize(horizontal: false, vertical: true) }
                Text(valueNotice)
                if path?.isPositional == true { Text("This selection uses an array position. Its meaning may change when the source reorders items.") }
            }
            Section("Presentation") {
                TextField("Label", text: $field.label).autocorrectionDisabled()
                    .accessibilityIdentifier("source-field-label")
                TextField("Unit (optional)", text: $field.unit).autocorrectionDisabled()
                    .accessibilityIdentifier("source-field-unit")
                Text("Units are labels only; entering a unit does not convert the source value.")
                Text("Editing presentation preserves this field's identity, path and configured type.")
            }
            if field.label.count > 120 || field.unit.count > 80 {
                Text("Use at most 120 characters for the label and 80 for the unit.")
            }
            #if os(tvOS)
            applyButton
            #endif
            Button("Remove from draft", role: .destructive) { onRemove(); dismiss() }
                .accessibilityIdentifier("source-field-remove")
            #if os(tvOS)
            Button("Cancel field edit") { dismiss() }
            #endif
        }
        .editorTitle(String(localized: "Edit field"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    EditorBarLabel("Cancel", systemImage: "xmark")
                }
            }
            ToolbarItem(placement: .confirmationAction) { applyButton }
        }
        #endif
    }
    private var applyButton: some View {
        Button { onApply(field); dismiss() } label: {
            EditorBarLabel("Apply to draft", systemImage: "checkmark")
        }
            .disabled(field.label.count > 120 || field.unit.count > 80)
            .accessibilityIdentifier("source-field-apply")
    }
}
