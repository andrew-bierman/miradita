import SwiftUI

struct DashboardSectionEditor: View {
    let existing: DashboardConfiguration.Section?
    let configuration: DashboardConfiguration
    let save: (String) -> Bool
    let move: (Int) -> Bool
    let remove: (String?) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var destination = ""
    @State private var confirmRemoval = false
    @State private var error: String?

    init(existing: DashboardConfiguration.Section?, configuration: DashboardConfiguration,
         save: @escaping (String) -> Bool, move: @escaping (Int) -> Bool,
         remove: @escaping (String?) -> Bool) {
        self.existing = existing; self.configuration = configuration
        self.save = save; self.move = move; self.remove = remove
        _title = State(initialValue: existing?.title ?? "")
    }
    private var destinations: [DashboardConfiguration.Section] {
        (configuration.sections ?? []).filter { $0.id != existing?.id }
    }
    private var index: Int? { configuration.sections?.firstIndex { $0.id == existing?.id } }
    private var populated: Bool { existing?.cardIDs.isEmpty == false }
    var body: some View {
        Form {
            #if !os(tvOS)
            if let error { Text(error).foregroundStyle(.orange) }
            #endif
            Section("Section name") {
                TextField("Section title", text: $title).accessibilityIdentifier("section-title")
                Text("Section names are independent of source groups. Cards keep their sources and identities.")
                    .foregroundStyle(.secondary)
            }
            #if os(tvOS)
            Button("Update draft", action: finish).accessibilityIdentifier("section-save")
            #endif
            if existing != nil {
                Section("Order") {
                    Button("Move section earlier") { if move(-1) { error = nil } }
                        .disabled(index == nil || index == 0).accessibilityIdentifier("section-earlier")
                    Button("Move section later") { if move(1) { error = nil } }
                        .disabled(index == nil || index == (configuration.sections?.count ?? 0) - 1)
                        .accessibilityIdentifier("section-later")
                }
                Section("Remove section, keep cards") {
                    if populated {
                        Picker("Move cards to", selection: $destination) {
                            Text(destinations.isEmpty ? "Keep cards ungrouped" : "Choose a destination").tag("")
                            ForEach(destinations) { Text(configuration.sectionChoiceLabel($0)).tag($0.id) }
                        }
                        #if os(tvOS)
                        .pickerStyle(.navigationLink)
                        #endif
                        .accessibilityIdentifier("section-remove-destination")
                        Text(destinations.isEmpty
                             ? "Removing the final section keeps every card in its current order, without grouping."
                             : "Every card moves to the chosen section. No card or source is deleted.")
                            .foregroundStyle(.secondary)
                    }
                    Button("Remove section", role: .destructive) { confirmRemoval = true }
                        .disabled(populated && !destinations.isEmpty && destination.isEmpty)
                        .accessibilityIdentifier("section-remove")
                }
            }
            #if os(tvOS)
            if let error { Text(error).foregroundStyle(.orange) }
            Button("Cancel", role: .cancel) { dismiss() }.accessibilityIdentifier("section-cancel")
            #endif
        }
        .editorTitle(existing == nil ? String(localized: "Add section") : String(localized: "Edit section"))
        #if !os(tvOS)
        // Cancel replaces Back so the discarded edit has one exit.
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { dismiss() } label: {
                    EditorBarLabel("Cancel", systemImage: "xmark")
                }
                .accessibilityIdentifier("section-cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: finish) {
                    EditorBarLabel("Update draft", systemImage: "checkmark")
                }
                .accessibilityIdentifier("section-save")
            }
        }
        #endif
        .alert("Remove section?", isPresented: $confirmRemoval) {
            Button("Remove section, keep cards", role: .destructive, action: removeConfirmed)
                .accessibilityIdentifier("section-remove-confirm")
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Only the section is removed from the draft. Its cards remain. Done saves; Cancel discards.")
        }
    }
    private func finish() {
        guard save(title.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = String(localized: "Use a section name from 1 to 120 characters. Your draft is preserved.")
            return
        }
        dismiss()
    }
    private func removeConfirmed() {
        guard remove(destination.isEmpty ? nil : destination) else {
            error = String(localized: "Choose another section for these cards. Nothing was removed.")
            return
        }
        dismiss()
    }
}
