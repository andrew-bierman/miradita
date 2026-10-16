import SwiftUI

struct ConfigurationView: View {
    @Environment(\.capabilityPolicy) private var policy
    @Environment(\.locale) private var locale
    let store: ConfigurationStore
    let deployment: DeploymentStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var initializedDraft = false
    @State private var refreshDraftAfterMetrics = false
    @State private var showAdvanced = false
    @State private var showSources = false
    @State private var showHostMetrics = false
    @State private var url = ""
    @State private var homepageLoading = false
    @State private var homepageError: String?
    @State private var importError: String?
    @State private var download: Task<Void, Never>?
    @State private var candidate: DashboardConfiguration?
    @State private var boardPreview: BoardImportPreview?
    @State private var showImportReport = false
    @State private var showSavedImport = false
    @State private var replacement: DashboardConfiguration?
    @State private var confirmReplacement = false
    private var busy: Bool { store.loading || homepageLoading }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Dashboard setup").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Make this screen yours. Adjust the current layout, connect sources, or preview a dashboard before using it.").foregroundStyle(.secondary)
                Text("Saved layout: \(store.configuration.title)").font(.headline)
                    .accessibilityIdentifier("configuration-saved-title")
                Text("\(store.configuration.cards.count) cards • \(deployment.configuration.sources.count) configured sources")
                    .foregroundStyle(.secondary)
                if store.configuration.importEvidence != nil {
                    Button("Inspect saved import") { showSavedImport = true }
                        .accessibilityIdentifier("configuration-saved-import")
                    Text("The saved source snapshot records the import, including unsupported content. Later layout edits do not rewrite that original evidence.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !store.configuration.cards.isEmpty {
                    Button("Card layout & metrics") {
                        let saved = String(data: (try? store.configuration.encoded()) ?? Data(), encoding: .utf8) ?? ""
                        refreshDraftAfterMetrics = draft == saved
                        showHostMetrics = true
                    }
                        .accessibilityIdentifier("configure-host-metrics").disabled(busy)
                }
                Button("Configure sources") { showSources = true }
                    .accessibilityIdentifier("configuration-sources").disabled(busy)
                Text("Import a dashboard").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("Enter a configuration URL from your dashboard administrator. Previewing leaves your saved layout unchanged.").foregroundStyle(.secondary)
                TextField("HTTPS configuration URL", text: $url).autocorrectionDisabled()
                    .accessibilityIdentifier("configuration-url").disabled(busy)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                Button("Preview configuration URL") {
                    candidate = nil; boardPreview = nil; homepageError = nil; importError = nil
                    download = Task {
                        let result = await store.load(from: url)
                        if !Task.isCancelled { candidate = result; importError = store.error }
                    }
                }.disabled(busy || url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("configuration-preview")
                Text("Use HTTPS without a login, query, or fragment. Redirects are not accepted. This URL is not saved.").font(.caption).foregroundStyle(.secondary)
                Button("Preview current Homepage") { previewHomepage() }
                    .disabled(busy || !policy.allows(.homepage) || deployment.configuration.boardURL == nil)
                    .accessibilityIdentifier("configuration-homepage")
                if deployment.configuration.boardURL == nil {
                    Text("To import Homepage, first add its board endpoint in Configure sources.").font(.caption).foregroundStyle(.secondary)
                }
                if let candidate {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Ready to use: \(candidate.title)").font(.title2.bold())
                            .accessibilityIdentifier("configuration-preview-title")
                        Text("\(candidate.cards.count) cards • \(candidate.columns) columns")
                        ForEach(candidate.cards.filter { $0.notice != nil || policy.resolve(card: $0, source: deployment.configuration.source(id: $0.binding.source)) != nil }) { card in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(card.title ?? card.id).bold()
                                if let notice = card.notice { Text(notice) }
                                if let reason = policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) { Text(reason) }
                            }.font(.caption)
                        }
                        if let boardPreview {
                            Button("Inspect import coverage") { showImportReport = true }
                                .accessibilityIdentifier("configuration-import-coverage")
                            Text(boardPreview.report.normalization).font(.caption)
                        }
                        Text("Using this dashboard replaces your saved layout. Your source connections stay unchanged.").foregroundStyle(.secondary)
                        Button("Use dashboard") { apply(candidate); self.candidate = nil; boardPreview = nil }
                            .accessibilityIdentifier("configuration-use-preview").disabled(busy)
                        Button("Cancel preview") { self.candidate = nil; boardPreview = nil }
                            .accessibilityIdentifier("configuration-cancel-preview")
                    }.padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                if homepageLoading { ProgressView("Reading Homepage configuration…") }
                if store.loading { ProgressView("Previewing configuration…") }
                if let homepageError { Text(homepageError).foregroundStyle(.orange) }
                if let error = importError { Text(error).foregroundStyle(.orange) }
                Button(showAdvanced ? "Hide advanced options" : "Advanced: JSON & layout replacement") { showAdvanced.toggle() }
                    .disabled(busy).accessibilityIdentifier("configuration-advanced")
                if showAdvanced {
                    Section("Advanced sources") {
                        Text(policy.allows(.homarrImport) ? "Paste native configuration or an experimental decoded Homarr export. Homarr import does not connect to a live backend. Never include credentials." : "Paste native configuration. Homarr import is unavailable in this release. Never include credentials.").foregroundStyle(.secondary)
                        #if os(tvOS)
                        TextField("Configuration or Homarr board JSON", text: $draft).autocorrectionDisabled().textInputAutocapitalization(.never)
                        #else
                        TextEditor(text: $draft).font(.system(.body, design: .monospaced)).frame(minHeight: 260).accessibilityLabel("Configuration JSON")
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                        #endif
                        Button("Preview JSON") {
                            candidate = nil; boardPreview = nil; homepageError = nil; importError = nil
                            do { candidate = try ConfigurationStore.preview(Data(draft.utf8), policy: policy) }
                            catch { homepageError = (error as? ConfigurationError ?? .invalid).localizedDescription }
                        }.accessibilityIdentifier("configuration-apply")
                        Button("Reset layout") { replacement = .standard; confirmReplacement = true }
                            .accessibilityIdentifier("configuration-reset")
                        Button("Example board") { replacement = .showcase; confirmReplacement = true }
                            .accessibilityIdentifier("configuration-example")
                        Text("The example board contains demo data. Reset and Example board replace only the saved layout after confirmation.").font(.caption).foregroundStyle(.secondary)
                    }.padding(.top)
                    .disabled(busy)
                }
                Button("Close") { dismiss() }.accessibilityIdentifier("configuration-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }.padding(32)
        }
        .background(.background)
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 580)
        #endif
        .editorPresentation(isPresented: $showSources) { NavigationStack { DeploymentView(store: deployment) } }
        .editorPresentation(isPresented: $showHostMetrics, onDismiss: {
            if refreshDraftAfterMetrics { updateDraft() }
        }) { HostMetricVisibilityView(store: store) }
        .editorPresentation(isPresented: $showImportReport) {
            if let boardPreview { NavigationStack { BoardImportReportView(report: boardPreview.report, document: boardPreview.document, saved: false) } }
        }
        .editorPresentation(isPresented: $showSavedImport) {
            if let evidence = store.configuration.importEvidence {
                NavigationStack { BoardImportReportView(report: evidence.report, document: evidence.sourceDocument, saved: true) }
            }
        }
        .alert("Replace saved layout?", isPresented: $confirmReplacement) {
            Button("Replace layout", role: .destructive) {
                if let replacement { apply(replacement); candidate = nil; boardPreview = nil }
                replacement = nil
            }
            Button("Cancel", role: .cancel) { replacement = nil }
        } message: { Text("Your current card layout will be replaced. Source connections will stay unchanged.") }
        .onAppear {
            if !initializedDraft { updateDraft(); importError = store.error; initializedDraft = true }
        }
        .onDisappear {
            guard !showSources, !showHostMetrics, !showImportReport, !showSavedImport else { return }
            download?.cancel(); draft = ""; url = ""; candidate = nil; boardPreview = nil
        }
    }
    private func previewHomepage() {
        candidate = nil; boardPreview = nil; homepageLoading = true; homepageError = nil; importError = nil
        let generation = deployment.generation
        download = Task {
            defer { homepageLoading = false }
            do {
                let board = try await OperationalClient().fetchConfiguredBoardPreview(deployment: deployment.configuration)
                try Task.checkCancellation()
                guard generation == deployment.generation else { return }
                candidate = board.configuration
                boardPreview = board
            } catch is CancellationError { }
            catch let error as BoardImportPreviewError { homepageError = error.localizedDescription }
            catch { homepageError = String(localized: "Could not read Homepage. Check the board endpoint and this device’s network access in Configure sources, then try again. Your current board is unchanged.", locale: locale) }
        }
    }
    private func updateDraft() { draft = String(data: (try? store.configuration.encoded()) ?? Data(), encoding: .utf8) ?? "" }
    private func apply(_ config: DashboardConfiguration) {
        if let data = try? config.encoded(), store.apply(data) { updateDraft(); homepageError = nil }
        importError = store.error
    }
}

struct HostMetricVisibilityView: View {
    @Environment(\.locale) private var locale
    let store: ConfigurationStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Card layout & metrics").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Choose each card’s density and the sections shown in computer details. Changes save immediately. Computer CPU history remains available.").foregroundStyle(.secondary)
                ForEach(store.configuration.cards) { card in
                    VStack(alignment: .leading, spacing: 16) {
                        Text(card.title ?? (card.type == "hosts" ? (card.binding.hostId.map { String(localized: "Computer: \($0)", locale: locale) } ?? String(localized: "All computers", locale: locale)) : card.type))
                            .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Picker("Card density", selection: Binding(
                            get: { card.presentationDensity },
                            set: { setDensity($0, cardID: card.id) }
                        )) {
                            Text("Compact").tag(DashboardConfiguration.Density.compact)
                            Text("Standard").tag(DashboardConfiguration.Density.standard)
                            Text("Detailed").tag(DashboardConfiguration.Density.detailed)
                        }.accessibilityIdentifier("card-density-\(card.id)")
                        if card.type == "hosts" && card.binding.source == "beszel" {
                        ForEach(HostMetricSection.allCases) { section in
                            Toggle(section.localizedTitle(locale: locale), isOn: Binding(
                                get: { card.binding.fieldKeys?.contains(section.rawValue) ?? true },
                                set: { set(section, visible: $0, cardID: card.id) }
                            )).accessibilityIdentifier("metric-visibility-\(card.id)-\(section.rawValue)")
                        }
                        }
                    }
                }
                if let error = store.error { Text(error).foregroundStyle(.orange) }
                Button("Close") { dismiss() }.accessibilityIdentifier("metric-visibility-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }.padding(32)
        }
        .background(.background)
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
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
        config.cards[index].binding.fieldKeys = keys
        config.cards[index].binding.fieldLabels = config.cards[index].binding.fieldLabels?.filter { keys.contains($0.key) }
        if let data = try? config.encoded() { store.apply(data) }
    }
}

struct DeploymentView: View {
    let store: DeploymentStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var boardURL = ""
    @State private var confirmRemoval = false
    @State private var showAdvanced = false
    private func sourceType(_ presentation: OperationalSource.Presentation) -> LocalizedStringKey {
        switch presentation {
        case .statistics: "Statistics"
        case .list: "Activity list"
        case .health: "Service status"
        case .gauges: "Resource gauges"
        case .timeSeries: "Time-series charts"
        }
    }
    var body: some View {
        Form {
            Section("Saved sources") {
                if store.configuration.sources.isEmpty {
                    Text("No operational sources configured. Computer sign-in is available in Settings → Beszel sign-in.")
                }
                ForEach(store.configuration.sources) { source in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source.title).font(.headline)
                        Text(sourceType(source.presentation)).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Homepage board endpoint") {
                Text("Enter the endpoint that returns your Homepage board. Saving keeps existing sources and field mappings. Leave it blank to remove only the board address.")
                TextField("Board endpoint URL", text: $boardURL).autocorrectionDisabled()
                    .accessibilityIdentifier("deployment-board-url")
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                Text("HTTPS is supported. HTTP is limited to local or private networks. Never include passwords or tokens in the URL.").font(.caption).foregroundStyle(.secondary)
                Button("Save board endpoint") { if store.saveBoardURL(boardURL) { dismiss() } }
                    .accessibilityIdentifier("deployment-save-board-url")
                if let error = store.error { Text(error).foregroundStyle(.orange) }
            }
            Section {
                Button(showAdvanced ? "Hide advanced source options" : "Advanced: source JSON") { showAdvanced.toggle() }
                    .accessibilityIdentifier("deployment-advanced")
            }
            if showAdvanced {
                Section("Advanced sources") {
                    Text("Import sanitized endpoint and field mappings. Saved only on this device. Do not include credentials; authorization belongs at your adapter.")
                    #if os(tvOS)
                    TextField("Source JSON", text: $draft).autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("deployment-json")
                    #else
                    TextEditor(text: $draft).font(.system(.body, design: .monospaced)).frame(minHeight: 280).accessibilityIdentifier("deployment-json")
                    #endif
                    Button("Save sources") { if store.apply(Data(draft.utf8)) { dismiss() } }.accessibilityIdentifier("deployment-apply")
                    Button("Remove sources") { confirmRemoval = true }.accessibilityIdentifier("deployment-remove")
                }
            }
            Section {
                Button("Close") { dismiss() }.accessibilityIdentifier("deployment-close")
            }
        }
        .navigationTitle("Source configuration")
        .alert("Remove saved sources?", isPresented: $confirmRemoval) {
            Button("Remove sources", role: .destructive) { store.reset(); dismiss() }
            Button("Cancel", role: .cancel) { }
        } message: { Text("This removes operational sources and the Homepage board endpoint from this device. Your dashboard layout and computer sign-in stay unchanged.") }
        .onAppear {
            draft = String(data: (try? store.configuration.encoded()) ?? Data(), encoding: .utf8) ?? ""
            boardURL = store.configuration.boardURL?.absoluteString ?? ""
        }
        .background(.background)
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 540)
        #endif
    }
}

/// Shared inspector for a transient preview or a saved, redacted import snapshot.
private struct BoardImportReportView: View {
    let report: BoardImportReport
    let document: SourceDocument
    let saved: Bool
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Section("Coverage") {
                Text(report.normalization)
                Text(saved ? "This is the source snapshot recorded at import, not a fresh fetch or a claim that later layout edits match it. Known credential and connection fields are hidden; other source-provided text may be private." : "Inspection leaves your dashboard unchanged. Using this dashboard saves a bounded, redacted source snapshot and its import outcomes. Known credential and connection fields are hidden; other source-provided text may be private.")
                if let reason = report.unavailableReason { Text(reason) }
                if let root = document.root {
                    NavigationLink("Inspect original board") { SourceValueDetail(title: "Original board", value: root) }
                        .accessibilityIdentifier("import-original-board")
                }
            }
            Section("Source outcomes") {
                ForEach(report.entries.indices, id: \.self) { index in
                    let entry = report.entries[index]
                    NavigationLink {
                        SourceValueDetail(title: "Import outcome", value: .object([
                            .init(name: "Path", value: .string(entry.path.displayPath)),
                            .init(name: "Outcome", value: .string(outcomeTitle(entry.outcome))),
                            .init(name: "Reason", value: .string(entry.reason))
                        ]))
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.path.displayPath).lineLimit(2)
                            Text(outcomeTitle(entry.outcome)).font(.caption)
                        }
                    }
                }
            }
            Button("Done") { dismiss() }.accessibilityIdentifier("import-report-close")
        }.navigationTitle("Import coverage")
    }
    private func outcomeTitle(_ outcome: BoardImportReport.Outcome) -> String {
        switch outcome {
        case .retainedForInspection: "Inspection only"
        case .applied: "Applied"
        case .translated: "Translated"
        case .unsupported: "Unsupported"
        case .normalized: "Normalized"
        }
    }
}
