import SwiftUI

/// A value editor inside the parent layout transaction. Save here never writes storage.
struct DashboardCardEditor: View {
    let existing: DashboardConfiguration.Card?
    let sources: [OperationalSource]
    let hosts: [HostSnapshot]
    let snapshots: [String: WidgetSnapshot]
    let configuration: DashboardConfiguration
    let policy: CapabilityPolicy
    let isMissingSource: Bool
    let save: (DashboardConfiguration.Card, String?, Bool) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var card: DashboardConfiguration.Card
    @State private var title: String
    @State private var sourceChoiceID: String
    @State private var rebindRequested = false
    @State private var hostID: String
    @State private var sectionID: String
    @State private var error: String?
    @State private var showingFields = false

    init(existing: DashboardConfiguration.Card?, sources: [OperationalSource], hosts: [HostSnapshot],
         snapshots: [String: WidgetSnapshot], configuration: DashboardConfiguration,
         sectionID: String?, policy: CapabilityPolicy, isMissingSource: Bool,
         save: @escaping (DashboardConfiguration.Card, String?, Bool) -> Bool) {
        self.existing = existing; self.sources = sources; self.hosts = hosts
        self.snapshots = snapshots; self.configuration = configuration; self.policy = policy
        self.isMissingSource = isMissingSource; self.save = save
        let choice = DashboardCardSourceChoice.available(sources: sources, hosts: hosts, policy: policy, family: nil).first
        let initial = existing ?? .init(id: UUID().uuidString, type: choice?.family ?? "statistics",
                                       binding: .init(source: choice?.bindingSource ?? ""), size: .medium)
        _card = State(initialValue: initial); _title = State(initialValue: initial.title ?? "")
        _sourceChoiceID = State(initialValue: DashboardCardSourceChoice.choiceID(for: initial)); _hostID = State(initialValue: initial.binding.hostId ?? "")
        _sectionID = State(initialValue: sectionID ?? configuration.sections?.first?.id ?? "")
    }

    private var sections: [DashboardConfiguration.Section]? { configuration.sections }

    private var choices: [DashboardCardSourceChoice] {
        DashboardCardSourceChoice.available(sources: sources, hosts: hosts, policy: policy, family: existing?.type)
    }
    private var hasFixedExampleSource: Bool {
        !sources.contains(where: { $0.id == card.binding.source })
            && DashboardCardSnapshotResolver.isBuiltInDemoSource(card.binding.source)
            && snapshots[card.binding.source]?.config.provenance == .fixture
    }
    private var willReconnect: Bool {
        rebindRequested || existing.map { $0.binding.source != card.binding.source || $0.binding.hostId != card.binding.hostId } == true
    }
    var body: some View {
        Form {
            #if !os(tvOS)
            if let error { Section("Not saved") { Text(error).foregroundStyle(.orange) } }
            #endif
            Section("Card") {
                TextField("Title override", text: $title)
                    .accessibilityIdentifier("card-editor-title")
                Text("Leave the title empty to follow its source. Changes stay in the layout draft until Done.")
                    .foregroundStyle(.secondary)
                Picker("Source", selection: $sourceChoiceID) {
                    if !choices.contains(where: { $0.id == sourceChoiceID }) {
                        Text(hasFixedExampleSource ? "Synthetic example source" : card.binding.source.isEmpty ? "Choose a configured source" : "Saved source unavailable").tag(sourceChoiceID)
                    }
                    ForEach(choices) { Text($0.title).tag($0.id) }
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("card-editor-source")
                if choices.isEmpty {
                    Text(hasFixedExampleSource
                         ? "This card uses a fixed synthetic example. Its values, labels and presentation are editable."
                         : "No compatible source is available. Configure a source in Settings, or keep this card's saved binding.")
                        .foregroundStyle(.secondary)
                }
                if isMissingSource {
                    Text(willReconnect
                         ? "The selected source will be used when this layout is saved. Your labels and presentation remain."
                         : "This imported card is unavailable. Renaming keeps that state; explicitly use a compatible source to reconnect it.")
                        .foregroundStyle(.secondary)
                    Button(willReconnect ? "Keep current unavailable binding" : "Use selected source for this card") {
                        if willReconnect, let existing {
                            card.binding.source = existing.binding.source
                            card.binding.hostId = existing.binding.hostId
                            sourceChoiceID = DashboardCardSourceChoice.choiceID(for: existing)
                            hostID = existing.binding.hostId ?? ""
                            rebindRequested = false
                        } else { rebindRequested = true }
                    }
                    .disabled(!choices.contains(where: { $0.id == sourceChoiceID }))
                    .accessibilityIdentifier("card-editor-rebind")
                    .accessibilityValue(willReconnect ? "Selected source will be used" : "Unavailable binding retained")
                }
                if card.type == "hosts" {
                    Picker("Computer", selection: $hostID) {
                        Text("All computers").tag("")
                        if !hostID.isEmpty, !hosts.contains(where: { $0.id == hostID }) {
                            Text("Saved computer unavailable").tag(hostID)
                        }
                        ForEach(hosts) { Text($0.name).tag($0.id) }
                    }
                    #if os(tvOS)
                    .pickerStyle(.navigationLink)
                    #endif
                    .accessibilityIdentifier("card-editor-host")
                }
            }
            Section("Presentation") {
                Picker("Size", selection: $card.size) {
                    Text("Original size").tag(Optional<WidgetSize>.none)
                    Text("Small").tag(Optional(WidgetSize.small))
                    Text("Medium wide").tag(Optional(WidgetSize.medium))
                    Text("Large").tag(Optional(WidgetSize.large))
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("card-editor-size")
                Picker("Details", selection: $card.density) {
                    Text("Follow saved default").tag(Optional<DashboardConfiguration.Density>.none)
                    Text("Compact").tag(Optional(DashboardConfiguration.Density.compact))
                    Text("Standard").tag(Optional(DashboardConfiguration.Density.standard))
                    Text("More details").tag(Optional(DashboardConfiguration.Density.detailed))
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("card-editor-density")
                if let sections, !sections.isEmpty {
                    Picker("Section", selection: $sectionID) {
                        ForEach(sections) { Text(configuration.sectionChoiceLabel($0)).tag($0.id) }
                    }
                    #if os(tvOS)
                    .pickerStyle(.navigationLink)
                    #endif
                    .accessibilityIdentifier("card-editor-section")
                }
            }
            if ["statistics", "list", "health", "gauges", "timeSeries"].contains(card.type) {
                Button("Visible values and labels") { showingFields = true }
                    .accessibilityIdentifier("card-editor-fields")
            }
            #if os(tvOS)
            if let error { Section("Not saved") { Text(error).foregroundStyle(.orange) } }
            Button(existing == nil ? "Add to draft" : "Update draft", action: finish)
                .disabled(existing == nil && !choices.contains(where: { $0.id == sourceChoiceID }))
                .accessibilityIdentifier("card-editor-save")
            Button("Cancel", role: .cancel) { dismiss() }.accessibilityIdentifier("card-editor-cancel")
            #endif
        }
        .editorTitle(existing == nil ? String(localized: "Add card") : String(localized: "Edit card"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { dismiss() } label: {
                    EditorBarLabel("Cancel", systemImage: "xmark")
                }
                .accessibilityIdentifier("card-editor-cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: finish) {
                    if existing == nil {
                        EditorBarLabel("Add to draft", systemImage: "checkmark")
                    } else {
                        EditorBarLabel("Update draft", systemImage: "checkmark")
                    }
                }
                    .disabled(existing == nil && !choices.contains(where: { $0.id == sourceChoiceID }))
                    .accessibilityIdentifier("card-editor-save")
            }
        }
        #endif
        .navigationDestination(isPresented: $showingFields) {
            CardFieldSelectionEditor(original: card, source: sources.first { $0.id == card.binding.source },
                snapshot: snapshots[card.binding.source], savesToLayoutDraft: true) { edited in
                    card = edited
                    return true
                }
        }
        .onChange(of: sourceChoiceID) { _, value in
            guard let choice = choices.first(where: { $0.id == value }) else { return }
            card.type = choice.family; card.binding.source = choice.bindingSource
            if choice.family != "hosts" && choice.family != "hostChart" { card.binding.hostId = nil; hostID = "" }
            error = nil
        }
    }
    private func finish() {
        var candidate = card
        candidate.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : title
        if candidate.type == "hosts" { candidate.binding.hostId = hostID.isEmpty ? nil : hostID }
        guard save(candidate, sections?.isEmpty == false ? sectionID : nil, rebindRequested) else {
            error = String(localized: "This card could not be changed. Check the title, source and destination. Your saved layout is unchanged.")
            return
        }
        dismiss()
    }
}
