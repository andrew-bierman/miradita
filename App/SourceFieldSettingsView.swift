import SwiftUI

/// Embedded in the Settings navigation stack. Source and card drafts never share mutable state.
struct SourceFieldSettingsView: View {
    let deployment: DeploymentStore
    let configuration: ConfigurationStore
    let snapshots: [String: WidgetSnapshot]
    @State private var sourceDraft: OperationalSource?
    @State private var sourceDocumentDraft: SourceDocument?
    @State private var cardDraft: DashboardConfiguration.Card?
    @State private var cardSource: OperationalSource?
    @State private var editingSource = false
    @State private var editingCard = false

    var body: some View {
        List {
            Section {
                Text("Source fields define the available values. Each bound card can independently choose which fields to display and their order.")
            }
            if deployment.configuration.sources.isEmpty {
                Text("Configure a source before choosing its fields.")
            }
            ForEach(deployment.configuration.sources) { source in
                Section(source.title) {
                    Button("Edit available fields") {
                        sourceDraft = source
                        sourceDocumentDraft = snapshots[source.id]?.sourceDocument
                        editingSource = true
                    }
                    .accessibilityIdentifier("source-fields-open-" + source.id)
                    ForEach(configuration.configuration.cards.filter { $0.binding.source == source.id }) { card in
                        Button("Fields on \(card.title ?? card.id)") {
                            cardDraft = card
                            cardSource = source
                            editingCard = true
                        }
                        .accessibilityIdentifier("card-fields-open-" + card.id)
                    }
                    if !configuration.configuration.cards.contains(where: { $0.binding.source == source.id }) {
                        Text("No dashboard card is bound to this source.").font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Source and card fields")
        .navigationDestination(isPresented: $editingSource) {
            if let sourceDraft {
                SourceFieldsSaveView(deployment: deployment, source: sourceDraft,
                                     document: sourceDocumentDraft)
            }
        }
        .navigationDestination(isPresented: $editingCard) {
            if let cardDraft, let cardSource {
                CardFieldsDraftView(configuration: configuration, deployment: deployment,
                                    original: cardDraft, source: cardSource)
            }
        }
    }
}

private struct SourceFieldsSaveView: View {
    let deployment: DeploymentStore
    let source: OperationalSource
    let document: SourceDocument?
    @Environment(\.dismiss) private var dismiss
    @State private var saveError: String?
    @State private var showingError = false

    var body: some View {
        SourceFieldsEditor(source: source, document: document, onSave: { fields in
            if deployment.saveFields(expectedSource: source, fields: fields) {
                dismiss()
            } else {
                saveError = deployment.error ?? "Could not save these fields. Your draft and saved settings are unchanged."
                showingError = true
            }
        }, onCancel: { dismiss() })
        .alert("Fields were not saved", isPresented: $showingError) {
            Button("Continue editing", role: .cancel) { }
        } message: {
            Text(saveError ?? "Your draft is preserved. Reopen this editor if the source changed elsewhere.")
        }
    }
}

private struct CardFieldsDraftView: View {
    let configuration: ConfigurationStore
    let deployment: DeploymentStore
    let original: DashboardConfiguration.Card
    let source: OperationalSource
    let hadStorageError: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var allFields: Bool
    @State private var keys: [String]
    @State private var saveError: String?

    init(configuration: ConfigurationStore, deployment: DeploymentStore,
         original: DashboardConfiguration.Card, source: OperationalSource) {
        self.configuration = configuration
        self.deployment = deployment
        self.original = original
        self.source = source
        self.hadStorageError = configuration.error != nil
        _allFields = State(initialValue: original.binding.fieldKeys == nil)
        let configuredKeys = source.fields.map(\.key)
        let unavailableLabelKeys = (original.binding.fieldLabels ?? [:]).keys
            .filter { !configuredKeys.contains($0) }.sorted()
        _keys = State(initialValue: original.binding.fieldKeys ?? (configuredKeys + unavailableLabelKeys))
    }
    // This editor supports configured scalar fields, not adapter-owned dynamic rows.
    private var supported: Bool {
        source.activity == nil && source.homepageBeszel == nil
            && (original.type == "statistics" || original.type == "list")
    }
    private func label(_ key: String) -> String {
        original.binding.fieldLabels?[key]
            ?? source.fields.first(where: { $0.key == key }).map { $0.label.isEmpty ? $0.key : $0.label }
            ?? key
    }
    var body: some View {
        List {
            Section(original.title ?? original.id) {
                Text("Only this card's field selection changes. Source fields and other cards are preserved. Removing a field also removes its card-specific label; retained fields keep their labels.")
                if !supported {
                    Text("This editor supports configured fields on statistics and list cards. Typed providers and other card families need their own selection controls; the saved selection is unchanged.")
                }
            }
            if supported {
                Section("Selection mode") {
                    Toggle("All configured fields", isOn: $allFields)
                        .accessibilityIdentifier("card-fields-all")
                    Text(allFields
                         ? "This card follows the source's configured field order, including fields added later."
                         : "This card uses the explicit order below. Newly configured fields are not added automatically.")
                }
                if !allFields {
                    Section("Selected fields in display order") {
                        if keys.isEmpty { Text("No fields selected. Saving this selection displays no fields on this card.") }
                        ForEach(keys, id: \.self) { key in
                            NavigationLink {
                                selectionActions(key)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(label(key))
                                    if !source.fields.contains(where: { $0.key == key }) {
                                        Text("Unavailable in the source configuration — retained until you remove it.").font(.caption)
                                    }
                                }
                            }
                        }
                    }
                    Section("Add configured field") {
                        ForEach(source.fields.filter { !keys.contains($0.key) }, id: \.key) { field in
                            Button(label(field.key)) {
                                keys.append(field.key)
                                saveError = nil
                            }
                            .disabled(keys.count >= 32)
                        }
                        if keys.count >= 32 { Text("A card supports at most 32 selected fields.") }
                    }
                }
                if let saveError { Section("Not saved") { Text(saveError) } }
                Button("Save card fields") { save() }
                    .accessibilityIdentifier("card-fields-save")
            }
            Button("Cancel") { dismiss() }.accessibilityIdentifier("card-fields-cancel")
        }
        .navigationTitle("Card fields")
    }
    private func selectionActions(_ key: String) -> some View {
        CardFieldOrderActions(label: label(key), hasSavedLabel: original.binding.fieldLabels?[key] != nil,
                              canMoveEarlier: keys.first != key, canMoveLater: keys.last != key,
                              onMove: { offset in
            guard let index = keys.firstIndex(of: key), keys.indices.contains(index + offset) else { return }
            keys.swapAt(index, index + offset)
            saveError = nil
        }, onRemove: {
            keys.removeAll { $0 == key }
            saveError = nil
        })
    }
    private func save() {
        guard supported else { return }
        guard !hadStorageError, configuration.error == nil else {
            saveError = "The dashboard has a configuration error. Cancel and resolve it before saving field selections. The original stored configuration is unchanged."
            return
        }
        var candidate = configuration.configuration
        guard let index = candidate.cards.firstIndex(where: { $0.id == original.id }),
              candidate.cards[index] == original else {
            saveError = "This card changed or was removed since this draft opened. Cancel and reopen it before saving. Nothing was changed."
            return
        }
        guard deployment.configuration.source(id: source.id) == source else {
            saveError = "The available source fields changed. Cancel and reopen this draft to choose from the current fields. Nothing was changed."
            return
        }
        candidate.cards[index].binding.fieldKeys = allFields ? nil : keys
        if !allFields, let labels = original.binding.fieldLabels {
            candidate.cards[index].binding.fieldLabels = labels.filter { keys.contains($0.key) }
        }
        do {
            let data = try candidate.validated().encoded()
            guard configuration.apply(data) else {
                saveError = "Could not save this card selection. Your draft and saved dashboard are unchanged."
                return
            }
            dismiss()
        } catch {
            saveError = "This card selection is invalid. Keep unique field identities and at most 32 fields. Your draft and saved dashboard are unchanged."
        }
    }
}

private struct CardFieldOrderActions: View {
    let label: String
    let hasSavedLabel: Bool
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    let onMove: (Int) -> Void
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Button("Move earlier") { onMove(-1); dismiss() }.disabled(!canMoveEarlier)
            Button("Move later") { onMove(1); dismiss() }.disabled(!canMoveLater)
            if hasSavedLabel {
                Text("Removing this field also removes its card-specific label when you save. Other field labels are preserved.")
            }
            Button("Remove from selection", role: .destructive) { onRemove(); dismiss() }
            Button("Back") { dismiss() }
        }
        .navigationTitle(label)
    }
}
