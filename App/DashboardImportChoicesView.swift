import SwiftUI

/// Import decisions remain a draft until the owning configuration store accepts its captured target.
struct DashboardImportChoicesView: View {
    let baseline: SourceLayoutBaseline
    let original: DashboardOwnedLayout
    let inventory: HomepageLayoutInventory?
    let evidence: BoardImportEvidence?
    let sourceCardContext: [String: String]
    let apply: (DashboardOwnedLayout) -> (saved: Bool, error: String?)
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 1
    @State private var cardSelections: [String: String] = [:]
    @State private var destinations: [String: String] = [:]
    @State private var sectionSelections: [String: String] = [:]
    @State private var resetCards = Set<String>()
    @State private var removeCards = Set<String>()
    @State private var resetBoard = false
    @State private var additionOrder: [String] = []
    @State private var error: String?
    @State private var newCardIDs: [String: String]
    @State private var newSectionIDs: [String: String]

    init(baseline: SourceLayoutBaseline, original: DashboardOwnedLayout, inventory: HomepageLayoutInventory? = nil, evidence: BoardImportEvidence? = nil, sourceCardContext: [String: String] = [:], apply: @escaping (DashboardOwnedLayout) -> (saved: Bool, error: String?)) {
        self.baseline = baseline; self.original = original; self.inventory = inventory; self.evidence = evidence; self.apply = apply
        self.sourceCardContext = sourceCardContext
        _newCardIDs = State(initialValue: Dictionary(uniqueKeysWithValues: baseline.cards.map { ($0.id, UUID().uuidString) }))
        _newSectionIDs = State(initialValue: Dictionary(uniqueKeysWithValues: (baseline.sections ?? []).map { ($0.id, UUID().uuidString) }))
    }

    var body: some View {
        let review = evaluate()
        Form {
            #if !os(tvOS)
            problems(reason: review.preview?.conflicts.isEmpty != false ? review.error : nil)
            #endif
            Section("Import behavior") {
                if let preview = review.preview {
                    Text("Source cards: \(baseline.cards.count) • Selected: \(preview.cardMappings.count) • Unselected: \(preview.unselectedCardIDs.count)")
                        .accessibilityIdentifier("import-ownership-counts")
                    Text("Saved cards: \(original.configuration.cards.count) • Result: \(preview.proposedCardCount) of 32")
                        .accessibilityIdentifier("import-ownership-proposed-count")
                }
                Picker("Use source for", selection: $mode) {
                    Text("Use source grouping").tag(0)
                    Text("Data only").tag(1)
                    Text("Reimport, keep my changes").tag(2)
                }.accessibilityIdentifier("import-ownership-mode")
                Text("Data only keeps your arrangement. Reimport keeps your customization. Source grouping and service order are available; Homepage’s columns, tabs and header settings are unavailable.")
                    .font(.caption).foregroundStyle(.secondary)
                if mode != 1 {
                    Toggle("Reset board presentation to available source values", isOn: $resetBoard)
                }
            }
            Section("Source cards") {
                Text("Only unique source matches are automatic. New cards stay unselected. Choose how to handle unmatched items; Keep existing reconnects a saved card.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(baseline.cards, id: \.id) { entity in
                    Picker(selection: cardSelection(entity.id)) {
                        Text("Match automatically").tag("auto")
                        Text("Leave out").tag("skip")
                        Text("Add new card").tag("new")
                        ForEach(original.configuration.cards) { card in
                            Text(existingCardLabel(card)).tag("retain:" + card.id)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(entity.card.title ?? entity.id).font(.headline)
                            if let context = incomingCardContext(entity) { Text(context).font(.caption) }
                        }
                    }.accessibilityIdentifier("import-card-choice-\(entity.id)")
                        .accessibilityLabel(Text("Import decision for \(entity.card.title ?? entity.id)" + (incomingCardContext(entity).map { ", " + $0 } ?? "")))
                    if cardSelections[entity.id] == "new", mode == 1, original.configuration.sections != nil {
                        Picker("Destination section", selection: destination(entity.id)) {
                            Text("Choose a section").tag("")
                            ForEach(original.configuration.orderedSections) { section in Text(existingSectionLabel(section)).tag(section.id) }
                        }
                    }
                }
            }
            if mode != 1, let sections = baseline.sections {
                Section("Source group destinations") {
                    Text("Choose where selected groups belong. A group name alone does not identify a saved section.").font(.caption)
                    ForEach(sections, id: \.id) { section in
                        Picker(section.title, selection: sectionSelection(section.id)) {
                            Text("Match automatically").tag("")
                            Text("Create a new native section").tag("new")
                            ForEach(original.configuration.sections ?? []) { native in Text(existingSectionLabel(native)).tag(native.id) }
                        }.accessibilityIdentifier("import-section-choice-\(section.id)")
                    }
                }
            }
            let sourceTargets = Set(review.preview?.cardMappings.values.map { $0 } ?? [])
            let customizedSourceCards = original.configuration.cards.filter { sourceTargets.contains($0.id) && original.ownership.overrides.cards[$0.id] != nil }
            if mode != 1, !customizedSourceCards.isEmpty {
                Section("Native customization") {
                    ForEach(customizedSourceCards) { card in
                        Toggle("Use source values: \(card.title ?? card.id)", isOn: resetting(card.id))
                            .accessibilityIdentifier("import-reset-card-\(card.id)")
                    }
                }
            }
            if let preview = review.preview {
                Section("Complete change review") {
                    ForEach(Array(preview.changes.filter { $0.kind != .unsupported }.enumerated()), id: \.offset) { _, change in
                        Text("\(changeTitle(change.kind)): \(sourceTitle(change.sourceID, nativeID: change.nativeID))")
                    }
                    ForEach(Array(preview.conflicts.enumerated()), id: \.offset) { _, conflict in
                        Text(conflictDescription(conflict)).foregroundStyle(.orange)
                            .accessibilityIdentifier("import-conflict-\(conflict.sourceID)")
                    }
                    ForEach(Array(baseline.unsupported.enumerated()), id: \.offset) { _, message in Text(message).font(.caption) }
                    ForEach(original.configuration.cards.filter { preview.removalReviewCardIDs.contains($0.id) }) { card in
                        Toggle("Remove missing card: \(card.title ?? card.id)", isOn: removing(card.id))
                            .accessibilityIdentifier("import-remove-card-\(card.id)")
                    }
                    Text("Native-only cards remain. Customized removed cards stay visibly missing until you remove or rebind them. No source connections are changed.").font(.caption)
                }
            } else {
                Section("Resolve selections") { Text("Each source item must use a different native card and each source group a different destination. Choose valid destinations before applying.") }
            }
            #if os(tvOS)
            problems(reason: review.preview?.conflicts.isEmpty != false ? review.error : nil)
            Button("Apply reviewed import", action: commit).disabled(review.candidate == nil)
                .accessibilityIdentifier("import-ownership-apply")
            Button("Cancel import", role: .cancel) { dismiss() }.accessibilityIdentifier("import-ownership-cancel")
            #endif
        }
        .formStyle(.grouped)
        .editorTitle(String(localized: "Review source import"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { dismiss() } label: {
                    EditorBarLabel("Cancel", systemImage: "xmark")
                }
                    .accessibilityLabel("Cancel import")
                    .accessibilityIdentifier("import-ownership-cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: commit) {
                    EditorBarLabel("Apply", systemImage: "checkmark")
                }
                    .disabled(review.candidate == nil)
                    .accessibilityLabel("Apply reviewed import")
                    .accessibilityIdentifier("import-ownership-apply")
            }
        }
        #endif
    }

    @ViewBuilder private func problems(reason: String?) -> some View {
        if let reason {
            Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                .accessibilityIdentifier("import-ownership-validation")
        }
        if let error { Text(error).foregroundStyle(.orange).accessibilityIdentifier("import-ownership-error") }
    }
    private func evaluate() -> (preview: DashboardLayoutReconciliation?, candidate: DashboardOwnedLayout?, error: String?) {
        do {
            let preview = try reconciliation()
            do { return (preview, try candidate(from: preview), nil) }
            catch {
                let message = preview.proposedCardCount > 32
                    ? "This layout would have \(preview.proposedCardCount) cards. Keep 32 or fewer by leaving out new items or choosing an existing card."
                    : error.localizedDescription
                return (preview, nil, message)
            }
        } catch { return (nil, nil, error.localizedDescription) }
    }
    private func candidate(from preview: DashboardLayoutReconciliation) throws -> DashboardOwnedLayout {
        var candidate = try DashboardLayoutResolver.resolve(preview)
        if let inventory { candidate.configuration.importEvidence = try inventory.evidence(selecting: candidate.ownership.cardMappings) }
        else { candidate.configuration.importEvidence = evidence ?? candidate.configuration.importEvidence }
        let encoded = try DashboardConfiguration.decode(candidate.configuration.encoded())
        guard encoded.importEvidence == candidate.configuration.importEvidence else { throw ConfigurationError.tooLarge }
        return try candidate.validated()
    }
    private func reconciliation() throws -> DashboardLayoutReconciliation {
        var choices = DashboardLayoutReconciliation.Choices(removedCardIDs: removeCards, resetCardOverrides: resetCards, resetBoardOverrides: resetBoard, additionOrder: additionOrder)
        for entity in baseline.cards {
            let selected = cardSelections[entity.id] ?? "auto"
            if selected == "skip" { choices.cards[entity.id] = .skip }
            else if selected == "new", let id = newCardIDs[entity.id] {
                choices.cards[entity.id] = .add(nativeID: id, destinationSectionID: destinations[entity.id].flatMap { $0.isEmpty ? nil : $0 })
            } else if selected.hasPrefix("retain:") { choices.cards[entity.id] = .retain(nativeID: String(selected.dropFirst(7))) }
        }
        for (id, selection) in sectionSelections where !selection.isEmpty {
            choices.sections[id] = selection == "new" ? newSectionIDs[id] : selection
        }
        return try .prepare(current: original, update: .available(baseline), mode: mode == 0 ? .sourceLayout : mode == 1 ? .dataOnly : .reimport, choices: choices)
    }
    private func commit() {
        do {
            let candidate = try candidate(from: reconciliation())
            let result = apply(candidate)
            if result.saved { dismiss() }
            else { error = result.error ?? "The layout or source changed. Preview again before applying. Saved layouts are unchanged." }
        } catch { self.error = error.localizedDescription }
    }
    private func cardSelection(_ id: String) -> Binding<String> {
        .init(get: { cardSelections[id] ?? "auto" }, set: { choice in
            if choice != "new" { additionOrder.removeAll { $0 == id } }
            else if !additionOrder.contains(id) { additionOrder.append(id) }
            cardSelections[id] = choice
        })
    }
    private func destination(_ id: String) -> Binding<String> { .init(get: { destinations[id] ?? "" }, set: { destinations[id] = $0 }) }
    private func sectionSelection(_ id: String) -> Binding<String> { .init(get: { sectionSelections[id] ?? "" }, set: { sectionSelections[id] = $0 }) }
    private func resetting(_ id: String) -> Binding<Bool> { .init(get: { resetCards.contains(id) }, set: { if $0 { resetCards.insert(id) } else { resetCards.remove(id) } }) }
    private func removing(_ id: String) -> Binding<Bool> { .init(get: { removeCards.contains(id) }, set: { if $0 { removeCards.insert(id) } else { removeCards.remove(id) } }) }
    private func incomingCardContext(_ entity: SourceLayoutBaseline.Card) -> String? {
        let title = entity.card.title ?? entity.id
        let peers = baseline.cards.filter { ($0.card.title ?? $0.id) == title }
        guard peers.count > 1 else { return nil }
        func context(_ card: SourceLayoutBaseline.Card) -> String {
            let group = baseline.sections?.first { $0.cardIDs.contains(card.id) }?.title
            return [group, sourceCardContext[card.id]].compactMap { $0 }.joined(separator: " · ")
        }
        let detail = context(entity)
        let indistinguishable = peers.filter { context($0) == detail }.count > 1
        let sameBinding = peers.filter { context($0) == detail && $0.card.binding.source == entity.card.binding.source }.count > 1
        let identity = sameBinding ? entity.id : entity.card.binding.source
        return [detail.isEmpty ? nil : detail, indistinguishable ? identity : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
    private func existingSectionLabel(_ section: DashboardConfiguration.Section) -> String {
        original.configuration.sectionChoiceLabel(section)
    }
    private func existingCardLabel(_ card: DashboardConfiguration.Card) -> String {
        let title = card.title ?? card.id
        let peers = original.configuration.cards.filter { ($0.title ?? $0.id) == title }
        guard peers.count > 1 else { return "Keep existing: \(title)" }
        func context(_ card: DashboardConfiguration.Card) -> String {
            let section = original.configuration.sections?.first { $0.cardIDs.contains(card.id) }?.title
            return [section, card.binding.source].compactMap { $0 }.joined(separator: " • ")
        }
        let detail = context(card)
        let indistinguishable = peers.filter { context($0) == detail }.count > 1
        return "Keep existing: \(title) • \(detail)" + (indistinguishable ? " • \(card.id)" : "")
    }
    private func sourceTitle(_ id: String, nativeID: String?) -> String {
        baseline.cards.first { $0.id == id }?.card.title ?? baseline.sections?.first { $0.id == id }?.title
            ?? original.configuration.cards.first { $0.id == (nativeID ?? id) }?.title ?? id
    }
    private func conflictDescription(_ conflict: DashboardLayoutReconciliation.Conflict) -> String {
        let title = sourceTitle(conflict.sourceID, nativeID: nil)
        switch conflict.reason {
        case .placementDestinationRequired:
            return "\(title): its saved placement belongs to an ungrouped layout. Choose Data only to keep that arrangement, or choose Use source values for this card before adopting source groups."
        case .sectionDestinationRequired:
            return "\(title): choose where this source group belongs."
        case .ambiguousIdentity:
            return "\(title): more than one source match. Keep an existing card, add a new card, or leave this item out."
        case .identityUnavailable:
            return "\(title): choose an existing card, add a new card, or leave this item out."
        }
    }
    private func changeTitle(_ kind: DashboardLayoutReconciliation.Change.Kind) -> String {
        switch kind { case .added: "Add / explicit rebind"; case .removed: "Remove"; case .renamed: "Source renamed"; case .updated: "Update source"; case .unselected: "Unselected"; case .missingSource: "Retain missing source"; case .unsupported: "Unsupported" }
    }

}
