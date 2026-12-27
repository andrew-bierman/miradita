import SwiftUI

struct CardFieldLabelEditor: View {
    let sourceLabel: String
    let save: (String?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var label: String
    @State private var error: String?

    init(sourceLabel: String, currentLabel: String?, save: @escaping (String?) -> Bool) {
        self.sourceLabel = sourceLabel; self.save = save
        _label = State(initialValue: currentLabel ?? "")
    }
    var body: some View {
        Form {
            Section("Only this card") {
                Text(sourceLabel).foregroundStyle(.secondary)
                TextField("Card label override", text: $label).accessibilityIdentifier("card-field-label")
                Text("An empty override follows the source label. Other cards keep their own labels.")
            }
            if let error { Text(error).foregroundStyle(.orange) }
            #if os(tvOS)
            saveButton
            #endif
            Button("Reset to source label") { finish(nil) }.accessibilityIdentifier("card-field-label-reset")
            #if os(tvOS)
            cancelButton
            #endif
        }
        .formStyle(.grouped)
        .editorTitle(String(localized: "Card label"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { cancelButton }
            ToolbarItem(placement: .confirmationAction) { saveButton }
        }
        #endif
    }
    private var saveButton: some View {
        Button { finish(label.isEmpty ? nil : label) } label: {
            EditorBarLabel("Use label", systemImage: "checkmark")
        }
        .accessibilityIdentifier("card-field-label-save")
    }
    private var cancelButton: some View {
        Button(role: .cancel) { dismiss() } label: {
            EditorBarLabel("Cancel", systemImage: "xmark")
        }
        .accessibilityIdentifier("card-field-label-cancel")
    }
    private func finish(_ value: String?) {
        guard save(value) else { error = String(localized: "Use a label no longer than 120 characters. Your draft is preserved."); return }
        dismiss()
    }
}
