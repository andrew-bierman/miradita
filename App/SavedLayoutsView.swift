import SwiftUI

/// Layouts share connection identifiers; selecting a board never copies or changes credentials.
struct SavedLayoutsView: View {
    let store: ConfigurationStore
    struct NameRequest: Identifiable {
        enum Operation { case create, createPreset(DashboardLayoutPreset), duplicate(String), rename(String) }
        let id = UUID()
        let operation: Operation
        let initialName: String
    }
    @State private var nameRequest: NameRequest?
    @State private var deleting: NamedDashboardLayout?
    @State private var confirmDelete = false

    var body: some View {
        List {
            if let error = store.error {
                Section {
                    Text(error).foregroundStyle(.orange)
                    Button("Reload saved layouts") { store.reloadSavedLayouts() }
                }
            }
            ForEach(store.layouts) { layout in
                Section(layout.name) {
                    Button {
                        _ = store.selectLayout(id: layout.id)
                    } label: {
                        Label(store.activeLayoutID == layout.id ? "Current layout" : "Use layout", systemImage: store.activeLayoutID == layout.id ? "checkmark.circle.fill" : "rectangle.stack")
                    }.accessibilityIdentifier("saved-layout-select-\(layout.id)")
                        .accessibilityValue(store.activeLayoutID == layout.id ? "Active" : "Saved")
                    Button("Duplicate") { nameRequest = .init(operation: .duplicate(layout.id), initialName: suggestedCopyName(layout.name)) }
                        .accessibilityIdentifier("saved-layout-duplicate-\(layout.id)")
                    Button("Rename") { nameRequest = .init(operation: .rename(layout.id), initialName: layout.name) }
                        .accessibilityIdentifier("saved-layout-rename-\(layout.id)")
                    Button("Delete", role: .destructive) { deleting = layout; confirmDelete = true }
                        .disabled(store.layouts.count == 1)
                        .accessibilityIdentifier("saved-layout-delete-\(layout.id)")
                }
            }
            Section {
                Button("New layout", systemImage: "plus") { nameRequest = .init(operation: .create, initialName: "") }
                    .accessibilityIdentifier("saved-layout-new")
                Text("New layouts start with computer cards. Duplicate a layout to keep its cards and source connections. Selection is local to this device.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Layout Presets") {
                ForEach(availablePresets) { preset in
                    Button {
                        nameRequest = .init(operation: .createPreset(preset), initialName: store.suggestedName(for: preset))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(preset.title, systemImage: preset.systemImage)
                            Text(preset.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("saved-layout-preset-\(preset.rawValue)")
                }
                Text("Presets create a new saved layout on this device without changing existing boards or source connections.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .editorTitle("Saved layouts")
        .sheet(item: $nameRequest) { request in
            NavigationStack {
                SavedLayoutNameEditor(initialName: request.initialName, store: store) { name in
                    switch request.operation {
                    case .create: store.createLayout(name: name)
                    case .createPreset(let preset): store.createLayout(from: preset, name: name)
                    case .duplicate(let id): store.duplicateLayout(id: id, name: name)
                    case .rename(let id): store.renameLayout(id: id, name: name)
                    }
                }
            }
        }
        .confirmationDialog("Delete layout?", isPresented: $confirmDelete, titleVisibility: .visible) {
            if let deleting {
                Button("Delete \(deleting.name)", role: .destructive) { _ = store.deleteLayout(id: deleting.id) }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This removes only the saved layout. Source connections and sign-in stay on this device.")
        }
    }
    private var availablePresets: [DashboardLayoutPreset] {
        DashboardLayoutPreset.allCases.filter { !$0.requiresHealthyDemo || store.policy.allows(.healthyDemo) }
    }
    private func suggestedCopyName(_ original: String) -> String {
        for number in 1...17 {
            let candidate = "\(original.prefix(60)) copy \(number)"
            if !store.layouts.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) { return candidate }
        }
        return "Copy"
    }
}
