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
            #if os(tvOS)
            saveButton
            cancelButton
            #endif
        }
        .formStyle(.grouped)
        .editorTitle("Layout name")
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { cancelButton }
            ToolbarItem(placement: .confirmationAction) { saveButton }
        }
        #endif
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 180)
        #endif
    }
    private var saveButton: some View {
        Button { if save(name) { dismiss() } } label: {
            EditorBarLabel("Save", systemImage: "checkmark")
        }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("saved-layout-name-save")
    }
    private var cancelButton: some View {
        Button { dismiss() } label: {
            EditorBarLabel("Cancel", systemImage: "xmark")
        }
        .accessibilityIdentifier("saved-layout-name-cancel")
    }
}
