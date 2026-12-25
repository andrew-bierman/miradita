import SwiftUI

struct CardFieldSelectionActions: View {
    let title: String
    let sourceLabel: String
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    let customSelection: Bool
    let currentLabel: String?
    let move: (Int) -> Bool
    let remove: () -> Bool
    let saveLabel: (String?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var showingLabel = false

    var body: some View {
        List {
            Button("Edit card label") { showingLabel = true }.accessibilityIdentifier("card-field-edit-label")
            if !customSelection {
                Text("Labels can follow all source values. Switch to custom selection to reorder or remove values.")
                    .foregroundStyle(.secondary)
            }
            Button("Move earlier") { if move(-1) { dismiss() } }.disabled(!canMoveEarlier)
            Button("Move later") { if move(1) { dismiss() } }.disabled(!canMoveLater)
            Button("Remove from selection", role: .destructive) { if remove() { dismiss() } }
                .disabled(!customSelection)
            #if !os(iOS)
            Button("Back") { dismiss() }
            #endif
        }
        .editorTitle(title)
        .navigationDestination(isPresented: $showingLabel) {
            CardFieldLabelEditor(sourceLabel: sourceLabel, currentLabel: currentLabel, save: saveLabel)
        }
    }
}
