import SwiftUI

/// Reused by Settings and the parent layout draft; the caller owns the save boundary.
struct CardFieldSelectionEditor: View {
    let original: DashboardConfiguration.Card
    let source: OperationalSource?
    let snapshot: WidgetSnapshot?
    let savesToLayoutDraft: Bool
    let externalError: String?
    let save: (DashboardConfiguration.Card) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selection: CardFieldSelection
    @State private var followsSource: Bool
    @State private var selectedKey: String?
    @State private var error: String?

    init(original: DashboardConfiguration.Card, source: OperationalSource?, snapshot: WidgetSnapshot?,
         savesToLayoutDraft: Bool, externalError: String? = nil,
         save: @escaping (DashboardConfiguration.Card) -> Bool) {
        self.original = original; self.source = source; self.snapshot = snapshot
        self.savesToLayoutDraft = savesToLayoutDraft; self.externalError = externalError; self.save = save
        _selection = State(initialValue: .init(binding: original.binding))
        _followsSource = State(initialValue: original.binding.fieldKeys == nil)
    }
    private var options: [CardFieldSelection.Option]? {
        var effective = original
        effective.binding.fieldKeys = selection.fieldKeys
        effective.binding.fieldLabels = selection.fieldLabels
        return CardFieldSelection.catalog(card: effective, source: source, snapshot: snapshot)
    }
    private func label(_ option: CardFieldSelection.Option) -> String {
        selection.fieldLabels?[option.id] ?? option.label
    }
    var body: some View {
        List {
            #if !os(tvOS)
            if options != nil { errorSection }
            #endif
            Section(original.title ?? original.id) {
                Text("Only this card's values, order and labels change. Source fields and other cards are preserved.")
                Text(savesToLayoutDraft
                     ? "Changes stay in the layout draft until Done. Cancel discards them."
                     : "Save card fields applies only to the layout where this editor opened.")
                    .foregroundStyle(.secondary)
            }
            if let options {
                Section("Selection mode") {
                    Toggle("Follow all source values", isOn: $followsSource)
                        .accessibilityIdentifier("card-fields-all")
                    Text(followsSource
                         ? "New source values appear automatically. You can customize labels without changing that behavior."
                         : "Use the explicit order below. Newly available values are not added automatically.")
                        .foregroundStyle(.secondary)
                }
                Section(followsSource ? "Source values and labels" : "Selected values in display order") {
                    let keys = selection.fieldKeys ?? options.map(\.id)
                    if keys.isEmpty { Text("No values selected. This card displays no values until you add one.") }
                    ForEach(keys.compactMap { key in options.first { $0.id == key } }) { option in
                        let key = option.id
                        Button { selectedKey = key } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(label(option))
                                if !option.isAvailable {
                                    Text("Unavailable — your saved identity and label are retained.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("card-fields-value-" + key)
                    }
                }
                if !followsSource {
                    if (selection.fieldKeys?.count ?? 0) > 32 {
                        Text("All values are retained in this draft. Choose 32 or fewer before saving by removing the values you do not want.")
                            .foregroundStyle(.secondary)
                    }
                    Section("Add available value") {
                        ForEach(options.filter { $0.isAvailable && !(selection.fieldKeys ?? []).contains($0.id) }) { option in
                            Button(option.label) { _ = selection.add(key: option.id, options: options); error = nil }
                                .disabled((selection.fieldKeys?.count ?? 0) >= 32)
                                .accessibilityIdentifier("card-fields-add-" + option.id)
                        }
                        if (selection.fieldKeys?.count ?? 0) >= 32 { Text("A card supports at most 32 selected fields.") }
                    }
                }
                #if os(tvOS)
                errorSection
                saveButton
                #endif
            } else {
                Text("This card has no usable native value identities. Its saved fields are preserved. Computer metric groups and host charts have separate controls.")
                    .foregroundStyle(.secondary)
            }
            #if os(tvOS)
            cancelButton
            #endif
        }
        .editorTitle(String(localized: "Card fields"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { cancelButton }
            if options != nil {
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        }
        #endif
        .onChange(of: followsSource) { _, all in
            if all { selection.useAllFields() }
            else if let options { selection.useExplicitSelection(options: options) }
            error = nil
        }
        .navigationDestination(item: $selectedKey) { key in
            if let option = options?.first(where: { $0.id == key }) {
                CardFieldSelectionActions(title: label(option), sourceLabel: option.label,
                    canMoveEarlier: selection.fieldKeys?.first != key && selection.fieldKeys != nil,
                    canMoveLater: selection.fieldKeys?.last != key && selection.fieldKeys != nil,
                    customSelection: !followsSource, currentLabel: selection.fieldLabels?[key],
                    move: { selection.move(key: key, by: $0) },
                    remove: { selection.remove(key: key) },
                    saveLabel: { selection.setLabel($0, for: key, options: options ?? []) })
            }
        }
    }
    @ViewBuilder private var errorSection: some View {
        if let message = externalError ?? error {
            Section("Not saved") { Text(message).foregroundStyle(.orange) }
        }
    }
    private var saveButton: some View {
        Button(action: finish) {
            if savesToLayoutDraft {
                EditorBarLabel("Update draft", systemImage: "checkmark")
            } else {
                EditorBarLabel("Save card fields", systemImage: "checkmark")
            }
        }
            .disabled((selection.fieldKeys?.count ?? 0) > 32)
            .accessibilityIdentifier("card-fields-save")
    }
    private var cancelButton: some View {
        Button(role: .cancel) { dismiss() } label: {
            EditorBarLabel("Cancel", systemImage: "xmark")
        }
        .accessibilityIdentifier("card-fields-cancel")
    }
    private func finish() {
        do {
            let card = try selection.applying(to: original)
            guard save(card) else {
                error = String(localized: "These fields could not be saved. Your draft and saved layout are preserved.")
                return
            }
            dismiss()
        } catch {
            self.error = String(localized: "Keep unique field identities, at most 32 fields and labels no longer than 120 characters. Your draft is preserved.")
        }
    }
}
