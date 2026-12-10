import SwiftUI

struct SavedLayoutNameEditor: View {
    let store: ConfigurationStore
    let save: (String) -> Bool
    @State private var name: String
    @Environment(\.dismiss) private var dismiss

    init(initialName: String, store: ConfigurationStore, save: @escaping (String) -> Bool) {
        self.store = store
        self.save = save
        _name = State(initialValue: initialName)
    }
    var body: some View {
        Form {
            TextField("Layout name", text: $name).accessibilityIdentifier("saved-layout-name")
            if let error = store.error { Text(error).foregroundStyle(.orange) }
            Button("Save") { if save(name) { dismiss() } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("saved-layout-name-save")
            Button("Cancel") { dismiss() }.accessibilityIdentifier("saved-layout-name-cancel")
        }.editorTitle("Layout name")
    }
}
