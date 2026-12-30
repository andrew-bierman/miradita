import SwiftUI

struct HostMetricVisibilityView: View {
    @Environment(\.locale) private var locale
    let store: ConfigurationStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
    }
    var body: some View {
        Form {
            if let error = store.error {
                Section { Text(error).foregroundStyle(.orange) }
            }
            Section {
                Text("Choose each card’s density and the sections shown in computer details. Changes save immediately. Computer CPU history remains available.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.configuration.cards) { card in
                Section {
                    Picker("Card density", selection: Binding(
                        get: { card.presentationDensity },
                        set: { setDensity($0, cardID: card.id) }
                    )) {
                        Text("Compact").tag(DashboardConfiguration.Density.compact)
                        Text("Standard").tag(DashboardConfiguration.Density.standard)
                        Text("Detailed").tag(DashboardConfiguration.Density.detailed)
                    }
                    #if os(tvOS)
                    .pickerStyle(.navigationLink)
                    #endif
                    .accessibilityIdentifier("card-density-\(card.id)")
                    if card.type == "hosts" && card.binding.source == "beszel" {
                        let visibleKeySet = card.binding.fieldKeys.map(Set.init)
                        ForEach(HostMetricSection.allCases) { section in
                            Toggle(isOn: Binding(
                                get: { visibleKeySet?.contains(section.rawValue) ?? true },
                                set: { set(section, visible: $0, cardID: card.id) }
                            )) {
                                Label(section.localizedTitle(locale: locale), systemImage: section.systemImage)
                            }
                            .accessibilityIdentifier("metric-visibility-\(card.id)-\(section.rawValue)")
                        }
                        if let visibleKeySet, visibleKeySet.count < HostMetricSection.allCases.count {
                            Button("Show all sections", systemImage: "eye") {
                                showAllSections(cardID: card.id)
                            }
                            .accessibilityIdentifier("metric-visibility-show-all-\(card.id)")
                        }
                    }
                } header: {
                    Text(cardTitle(card))
                }
            }
            #if os(tvOS)
            Section {
                Button("Close") { closeView() }.accessibilityIdentifier("metric-visibility-close")
            }
            #endif
        }
        .formStyle(.grouped)
        .editorTitle(String(localized: "Card layout & metrics", locale: locale))
        #if os(tvOS)
        .background(.background)
        #else
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { closeView() } label: { EditorBarLabel("Close", systemImage: "xmark") }
                    .accessibilityIdentifier("metric-visibility-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
        }
        #endif
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }
    private func cardTitle(_ card: DashboardConfiguration.Card) -> String {
        if let title = card.title { return title }
        guard card.type == "hosts" else { return card.type }
        return card.binding.hostId.map { String(localized: "Computer: \($0)", locale: locale) }
            ?? String(localized: "All computers", locale: locale)
    }
    private func setDensity(_ density: DashboardConfiguration.Density, cardID: String) {
        var config = store.configuration
        guard let index = config.cards.firstIndex(where: { $0.id == cardID }) else { return }
        config.cards[index].density = density
        config.cards[index].compact = nil
        if let data = try? config.encoded() { store.apply(data) }
    }
    private func set(_ section: HostMetricSection, visible: Bool, cardID: String) {
        var config = store.configuration
        guard let index = config.cards.firstIndex(where: { $0.id == cardID }) else { return }
        var keys = config.cards[index].binding.fieldKeys ?? HostMetricSection.allCases.map(\.rawValue)
        keys.removeAll { $0 == section.rawValue }
        if visible { keys.append(section.rawValue) }
        let allowed = Set(keys)
        config.cards[index].binding.fieldKeys = keys
        config.cards[index].binding.fieldLabels = config.cards[index].binding.fieldLabels?.filter { allowed.contains($0.key) }
        if let data = try? config.encoded() { store.apply(data) }
    }
    private func showAllSections(cardID: String) {
        var config = store.configuration
        guard let index = config.cards.firstIndex(where: { $0.id == cardID }) else { return }
        config.cards[index].binding.fieldKeys = nil
        if let data = try? config.encoded() { store.apply(data) }
    }
}
