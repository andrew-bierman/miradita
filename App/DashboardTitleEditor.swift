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
            TextField("Dashboard title", text: $title).accessibilityIdentifier("layout-title")
            Text("This is the dashboard's displayed title. Rename the saved layout separately in Settings → Saved layouts.")
                .foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.orange) }
            Button("Update draft", action: finish).accessibilityIdentifier("layout-title-save")
            Button("Cancel", role: .cancel) { dismiss() }.accessibilityIdentifier("layout-title-cancel")
        }
        .editorTitle(String(localized: "Dashboard title"))
    }
    private func finish() {
        guard save(title.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = String(localized: "Use a dashboard title from 1 to 120 characters. Your draft is preserved.")
            return
        }
        dismiss()
    }
}
