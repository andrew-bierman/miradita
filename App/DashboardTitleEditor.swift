import SwiftUI

struct DashboardTitleEditor: View {
    let save: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var error: String?
    init(title: String, save: @escaping (String) -> Bool) {
        self.save = save; _title = State(initialValue: title)
    }
    var body: some View {
        Form {
            Section {
                TextField("Dashboard title", text: $title).accessibilityIdentifier("layout-title")
                Text("This is the dashboard's displayed title. Rename the saved layout separately in Settings → Saved layouts.")
                    .foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.orange) }
            }
            #if os(tvOS)
            Button("Update draft", action: finish).accessibilityIdentifier("layout-title-save")
            Button("Cancel", role: .cancel) { dismiss() }.accessibilityIdentifier("layout-title-cancel")
            #endif
        }
        .editorTitle(String(localized: "Dashboard title"))
        #if !os(tvOS)
        // Cancel replaces Back so the discarded edit has one exit.
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { dismiss() } label: {
                    EditorBarLabel("Cancel", systemImage: "xmark")
                }
                .accessibilityIdentifier("layout-title-cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: finish) {
                    EditorBarLabel("Update draft", systemImage: "checkmark")
                }
                .accessibilityIdentifier("layout-title-save")
            }
        }
        #endif
    }
    private func finish() {
        guard save(title.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = String(localized: "Use a dashboard title from 1 to 120 characters. Your draft is preserved.")
            return
        }
        dismiss()
    }
}
