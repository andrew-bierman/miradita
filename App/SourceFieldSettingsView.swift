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
    @State private var cardLayoutID: String?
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
                            cardLayoutID = configuration.activeLayoutID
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
        .editorTitle(String(localized: "Source and card fields"))
        .navigationDestination(isPresented: $editingSource) {
            if let sourceDraft {
                SourceFieldsSaveView(deployment: deployment, source: sourceDraft,
                                     document: sourceDocumentDraft)
            }
        }
        .navigationDestination(isPresented: $editingCard) {
            if let cardDraft, let cardSource, let cardLayoutID {
                CardFieldsDraftView(configuration: configuration, deployment: deployment,
                                    original: cardDraft, source: cardSource, layoutID: cardLayoutID,
                                    snapshot: snapshots[cardSource.id])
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
    let layoutID: String
    let snapshot: WidgetSnapshot?
    @State private var saveError: String?

    var body: some View {
        CardFieldSelectionEditor(original: original, source: source, snapshot: snapshot,
            savesToLayoutDraft: false, externalError: saveError, save: save)
    }
    private func save(_ card: DashboardConfiguration.Card) -> Bool {
        guard configuration.error == nil else {
            saveError = String(localized: "Resolve the dashboard configuration error before saving. Your draft and saved layout are preserved.")
            return false
        }
        guard deployment.configuration.source(id: source.id) == source else {
            saveError = String(localized: "The source fields changed. Cancel and reopen this draft to use the current source. Nothing was saved.")
            return false
        }
        guard configuration.applyCardFields(.init(binding: card.binding), original: original,
                                             expectedLayoutID: layoutID) else {
            saveError = configuration.error
            return false
        }
        return true
    }
}
