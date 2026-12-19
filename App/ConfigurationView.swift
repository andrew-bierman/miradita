import SwiftUI

struct ConfigurationView: View {
    @Environment(\.capabilityPolicy) private var policy
    @Environment(\.locale) private var locale
    let store: ConfigurationStore
    let deployment: DeploymentStore
    let connections: SourceConnectionCoordinator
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
    @State private var inventory: HomepageLayoutInventory?
    @State private var importTarget: DashboardImportConfirmation?
    @State private var sourceBaseline: SourceLayoutBaseline?
    @State private var showOwnershipReview = false
    @State private var showImportReport = false
    @State private var showSavedImport = false
    @State private var replacement: DashboardConfiguration?
    @State private var replacementTarget: DashboardImportConfirmation?
    @State private var confirmReplacement = false
    private var busy: Bool { store.loading || homepageLoading }

    var body: some View {
        Group {
        #if os(tvOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Dashboard setup").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Make this screen yours. Adjust the current layout, connect sources, or preview a dashboard before using it.").foregroundStyle(.secondary)
                Text("Saved layout: \(store.configuration.title)").font(.headline)
                    .accessibilityIdentifier("configuration-saved-title")
                Text("^[\(store.configuration.cards.count) card](inflect: true) • ^[\(deployment.configuration.sources.count) configured source](inflect: true)")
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
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                Button("Preview configuration URL") {
                    candidate = nil; inventory = nil; homepageError = nil; importError = nil
                    captureImportTarget()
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
                if candidate != nil || inventory != nil {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(inventory == nil ? "Ready to use: \(candidate?.title ?? "Dashboard")" : "Homepage source inventory").font(.title2.bold())
                            .accessibilityIdentifier("configuration-preview-title")
                        if let inventory { Text("Source cards: \(inventory.cards.count) • Select up to 32 • Layout settings unavailable") }
                        else if let candidate { Text("\(candidate.cards.count) cards • \(candidate.columns) columns") }
                        ForEach((inventory?.cards ?? candidate?.cards ?? []).filter { $0.notice != nil || policy.resolve(card: $0, source: deployment.configuration.source(id: $0.binding.source)) != nil }) { card in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(card.title ?? card.id).bold()
                                if let notice = card.notice { Text(notice) }
                                if let reason = policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) { Text(reason) }
                            }.font(.caption)
                        }
                        if let inventory {
                            Button("Inspect import coverage") { showImportReport = true }
                                .accessibilityIdentifier("configuration-import-coverage")
                            Text(inventory.report.normalization).font(.caption)
                        }
                        Text(sourceBaseline == nil ? "Using this dashboard replaces the captured saved layout. Source connections stay unchanged." : "Review source additions and identity before importing. Native edits and source connections are preserved by default.").foregroundStyle(.secondary)
                        Button(sourceBaseline == nil ? "Use dashboard" : "Review import choices") {
                            if sourceBaseline != nil { showOwnershipReview = true }
                            else if let candidate, apply(candidate, confirmation: importTarget) { self.candidate = nil; inventory = nil }
                        }
                            .accessibilityIdentifier("configuration-use-preview").disabled(busy)
                        Button("Cancel preview") { self.candidate = nil; inventory = nil; sourceBaseline = nil; importTarget = nil }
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
                        TextField("Configuration or Homarr board JSON", text: $draft).autocorrectionDisabled().textInputAutocapitalization(.never)
                        Button("Preview JSON") {
                            candidate = nil; inventory = nil; homepageError = nil; importError = nil
                            captureImportTarget()
                            do { candidate = try ConfigurationStore.preview(Data(draft.utf8), policy: policy) }
                            catch { homepageError = (error as? ConfigurationError ?? .invalid).localizedDescription }
                        }.accessibilityIdentifier("configuration-apply")
                        Button("Reset layout") { replacement = .standard; replacementTarget = store.importConfirmation(sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision); confirmReplacement = true }
                            .accessibilityIdentifier("configuration-reset")
                        Button("Example board") { replacement = .showcase; replacementTarget = store.importConfirmation(sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision); confirmReplacement = true }
                            .accessibilityIdentifier("configuration-example")
                        Text("The example board contains demo data. Reset and Example board replace only the saved layout after confirmation.").font(.caption).foregroundStyle(.secondary)
                    }.padding(.top)
                    .disabled(busy)
                }
                Button("Close") { dismiss() }.accessibilityIdentifier("configuration-close")
            }.padding(32)
        }
        .background(.background)
        #else
        Form {
            Section {
                Text("Make this screen yours. Adjust the current layout, connect sources, or preview a dashboard before using it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                LabeledContent("Saved layout") {
                    Text(store.configuration.title)
                        .accessibilityIdentifier("configuration-saved-title")
                }
                Text("^[\(store.configuration.cards.count) card](inflect: true) • ^[\(deployment.configuration.sources.count) configured source](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Dashboard setup")
            }

            Section {
                if store.configuration.importEvidence != nil {
                    Button("Inspect saved import") { showSavedImport = true }
                        .accessibilityIdentifier("configuration-saved-import")
                }
                if !store.configuration.cards.isEmpty {
                    Button("Card layout & metrics") {
                        let saved = String(data: (try? store.configuration.encoded()) ?? Data(), encoding: .utf8) ?? ""
                        refreshDraftAfterMetrics = draft == saved
                        showHostMetrics = true
                    }
                    .accessibilityIdentifier("configure-host-metrics")
                    .disabled(busy)
                }
                Button("Configure sources") { showSources = true }
                    .accessibilityIdentifier("configuration-sources")
                    .disabled(busy)
            } header: {
                Text("Layout & sources")
            } footer: {
                if store.configuration.importEvidence != nil {
                    Text("The saved source snapshot records the import, including unsupported content. Later layout edits do not rewrite that original evidence.")
                }
            }

            Section {
                TextField("HTTPS configuration URL", text: $url, prompt: Text("https://example.com/miradita.json"))
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("configuration-url")
                    .disabled(busy)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                Button("Preview configuration URL") {
                    candidate = nil; inventory = nil; homepageError = nil; importError = nil
                    captureImportTarget()
                    download = Task {
                        let result = await store.load(from: url)
                        if !Task.isCancelled { candidate = result; importError = store.error }
                    }
                }
                .disabled(busy || url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("configuration-preview")
                Button("Preview current Homepage") { previewHomepage() }
                    .disabled(busy || !policy.allows(.homepage) || deployment.configuration.boardURL == nil)
                    .accessibilityIdentifier("configuration-homepage")
            } header: {
                Text("Import a dashboard")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enter a configuration URL from your dashboard administrator. Previewing leaves your saved layout unchanged.")
                    Text("Use HTTPS without a login, query, or fragment. Redirects are not accepted. This URL is not saved.")
                    if deployment.configuration.boardURL == nil {
                        Text("To import Homepage, first add its board endpoint in Configure sources.")
                    }
                }
            }

            if candidate != nil || inventory != nil {
                Section(inventory == nil ? "Ready to use: \(candidate?.title ?? "Dashboard")" : "Homepage source inventory") {
                    if let inventory {
                        Text("Source cards: \(inventory.cards.count) • Select up to 32 • Layout settings unavailable")
                            .accessibilityIdentifier("configuration-preview-title")
                    } else if let candidate {
                        Text("\(candidate.cards.count) cards • \(candidate.columns) columns")
                            .accessibilityIdentifier("configuration-preview-title")
                    }
                    ForEach((inventory?.cards ?? candidate?.cards ?? []).filter { $0.notice != nil || policy.resolve(card: $0, source: deployment.configuration.source(id: $0.binding.source)) != nil }) { card in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.title ?? card.id).bold()
                            if let notice = card.notice { Text(notice) }
                            if let reason = policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) { Text(reason) }
                        }.font(.caption)
                    }
                    if let inventory {
                        Button("Inspect import coverage") { showImportReport = true }
                            .accessibilityIdentifier("configuration-import-coverage")
                        Text(inventory.report.normalization).font(.caption)
                    }
                    Text(sourceBaseline == nil ? "Using this dashboard replaces the captured saved layout. Source connections stay unchanged." : "Review source additions and identity before importing. Native edits and source connections are preserved by default.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(sourceBaseline == nil ? "Use dashboard" : "Review import choices") {
                        if sourceBaseline != nil { showOwnershipReview = true }
                        else if let candidate, apply(candidate, confirmation: importTarget) { self.candidate = nil; inventory = nil }
                    }
                    .accessibilityIdentifier("configuration-use-preview")
                    .disabled(busy)
                    Button("Cancel preview", role: .cancel) { self.candidate = nil; inventory = nil; sourceBaseline = nil; importTarget = nil }
                        .accessibilityIdentifier("configuration-cancel-preview")
                }
            }

            if homepageLoading || store.loading || homepageError != nil || importError != nil {
                Section {
                    if homepageLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Reading Homepage configuration…")
                        }
                    }
                    if store.loading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Previewing configuration…")
                        }
                    }
                    if let homepageError {
                        Label(homepageError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    if let error = importError {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }

            Section {
                Button(showAdvanced ? "Hide advanced options" : "Advanced: JSON & layout replacement") { showAdvanced.toggle() }
                    .disabled(busy)
                    .accessibilityIdentifier("configuration-advanced")
            }

            if showAdvanced {
                Section {
                    Text(policy.allows(.homarrImport) ? "Paste native configuration or an experimental decoded Homarr export. Homarr import does not connect to a live backend. Never include credentials." : "Paste native configuration. Homarr import is unavailable in this release. Never include credentials.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $draft)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 220)
                        .accessibilityLabel("Configuration JSON")
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    Button("Preview JSON") {
                        candidate = nil; inventory = nil; homepageError = nil; importError = nil
                        captureImportTarget()
                        do { candidate = try ConfigurationStore.preview(Data(draft.utf8), policy: policy) }
                        catch { homepageError = (error as? ConfigurationError ?? .invalid).localizedDescription }
                    }
                    .accessibilityIdentifier("configuration-apply")
                    Button("Reset layout") {
                        replacement = .standard
                        replacementTarget = store.importConfirmation(sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision)
                        confirmReplacement = true
                    }
                    .accessibilityIdentifier("configuration-reset")
                    Button("Example board") {
                        replacement = .showcase
                        replacementTarget = store.importConfirmation(sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision)
                        confirmReplacement = true
                    }
                    .accessibilityIdentifier("configuration-example")
                } header: {
                    Text("Advanced sources")
                } footer: {
                    Text("The example board contains demo data. Reset and Example board replace only the saved layout after confirmation.")
                }
                .disabled(busy)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Dashboard setup")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
                    .accessibilityIdentifier("configuration-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
        }
        #if os(macOS)
        .frame(minWidth: 580, minHeight: 540)
        #endif
        #endif
        }
        .editorPresentation(isPresented: $showSources) { NavigationStack { DeploymentView(store: deployment, connections: connections) } }
        .editorPresentation(isPresented: $showHostMetrics, onDismiss: {
            if refreshDraftAfterMetrics { updateDraft() }
        }) { HostMetricVisibilityView(store: store) }
        .editorPresentation(isPresented: $showImportReport) {
            if let inventory { NavigationStack { BoardImportReportView(report: inventory.report, document: inventory.document, saved: false) } }
        }
        .editorPresentation(isPresented: $showOwnershipReview) {
            if let sourceBaseline, let importTarget {
                NavigationStack {
                    DashboardImportChoicesView(baseline: sourceBaseline, original: importTarget.original, inventory: inventory, evidence: candidate?.importEvidence,
                        sourceCardContext: Dictionary(uniqueKeysWithValues: deployment.configuration.sources.compactMap { source in
                            source.homepage.map { (source.id, String(localized: "Widget \($0.index + 1)")) }
                        })) { accepted in
                        let saved = store.applyImport(accepted, confirmation: importTarget, sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision)
                        if saved { updateDraft(); candidate = nil; inventory = nil; self.sourceBaseline = nil; self.importTarget = nil }
                        importError = store.error
                        return (saved: saved, error: store.error)
                    }
                }
            }
        }
        .editorPresentation(isPresented: $showSavedImport) {
            if let evidence = store.configuration.importEvidence {
                NavigationStack { BoardImportReportView(report: evidence.report, document: evidence.sourceDocument, saved: true) }
            }
        }
        .alert("Replace saved layout?", isPresented: $confirmReplacement) {
            Button("Replace layout", role: .destructive) {
                if let replacement { _ = apply(replacement, confirmation: replacementTarget); candidate = nil; inventory = nil; sourceBaseline = nil }
                replacement = nil; replacementTarget = nil
            }
            Button("Cancel", role: .cancel) { replacement = nil; replacementTarget = nil }
        } message: { Text("Your current card layout will be replaced. Source connections will stay unchanged.") }
        .onAppear {
            if !initializedDraft { updateDraft(); importError = store.error; initializedDraft = true }
        }
        .onChange(of: connections.revision) { _, _ in
            download?.cancel(); candidate = nil; inventory = nil; sourceBaseline = nil; importTarget = nil; showOwnershipReview = false; homepageError = nil; homepageLoading = false
        }
        .onChange(of: deployment.generation) { _, _ in
            download?.cancel(); candidate = nil; inventory = nil; sourceBaseline = nil; importTarget = nil; showOwnershipReview = false; homepageError = nil; homepageLoading = false
        }
        .onDisappear {
            guard !showSources, !showHostMetrics, !showImportReport, !showSavedImport, !showOwnershipReview else { return }
            download?.cancel(); draft = ""; url = ""; candidate = nil; inventory = nil
        }
    }
    private func previewHomepage() {
        candidate = nil; inventory = nil; homepageLoading = true; homepageError = nil; importError = nil
        captureImportTarget()
        let generation = deployment.generation
        let connectionRevision = connections.revision
        download = Task {
            defer { homepageLoading = false }
            do {
                let inventory = try await connections.client.fetchConfiguredBoardInventory(deployment: deployment.configuration)
                try Task.checkCancellation()
                guard generation == deployment.generation, connectionRevision == connections.revision else { return }
                sourceBaseline = try inventory.baseline(deployment: deployment.configuration)
                self.inventory = inventory
            } catch is CancellationError { }
            catch let error as BoardImportPreviewError { homepageError = error.localizedDescription }
            catch let error as SourceAuthorizationError { homepageError = error.localizedDescription }
            catch DashboardError.authentication { homepageError = String(localized: "This Homepage requires credentials. Open Settings → Homepage sources → Source credentials, assign this board endpoint, and retry.", locale: locale) }
            catch { homepageError = String(localized: "Could not read Homepage. Check the board endpoint and this device’s network access in Configure sources, then try again. Your current board is unchanged.", locale: locale) }
        }
    }
    private func updateDraft() { draft = String(data: (try? store.configuration.encoded()) ?? Data(), encoding: .utf8) ?? "" }
    private func captureImportTarget() {
        sourceBaseline = nil
        importTarget = store.importConfirmation(sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision)
    }
    @discardableResult private func apply(_ config: DashboardConfiguration, confirmation: DashboardImportConfirmation?) -> Bool {
        guard let confirmation, let candidate = try? DashboardLayoutOwnership.migrateNative(config) else {
            importError = DashboardOwnershipError.stalePreview.localizedDescription; return false
        }
        let saved = store.applyImport(candidate, confirmation: confirmation, sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision)
        if saved { updateDraft(); homepageError = nil }
        importError = store.error
        return saved
    }
}

struct DeploymentView: View {
    let store: DeploymentStore
    let connections: SourceConnectionCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var boardURL = ""
    @State private var initialized = false
    @State private var savedJSON = ""
    @State private var savedBoardText = ""
    @State private var capturedBoardURL: URL?
    @State private var expectedGeneration = 0
    @State private var removalGeneration = 0
    @State private var confirmRemoval = false
    @State private var confirmReload = false
    @State private var showAdvanced = false
    private var staleJSON: Bool { initialized && draft != savedJSON && expectedGeneration != store.generation }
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
            Section("Authentication") {
                NavigationLink("Source credentials") { SourceConnectionSettingsView(deployment: store, connections: connections) }
                    .accessibilityIdentifier("deployment-source-credentials")
            }
            Section("Homepage board endpoint") {
                Text("Enter the endpoint that returns your Homepage board. Saving keeps existing sources and field mappings. Leave it blank to remove only the board address.")
                TextField("Board endpoint URL", text: $boardURL).autocorrectionDisabled()
                    .accessibilityIdentifier("deployment-board-url")
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                Text("Use HTTP or HTTPS without embedded credentials. HTTP is unencrypted; enter credentials separately in Source credentials.").font(.caption).foregroundStyle(.secondary)
                Button("Save board endpoint") {
                    let text = boardURL, expectedBoard = capturedBoardURL
                    Task { if await connections.saveBoardURL(text, expectedBoardURL: expectedBoard, deployment: store) { dismiss() } }
                }
                    .accessibilityIdentifier("deployment-save-board-url")
                    .disabled(!initialized)
                if let error = store.error { Text(error).foregroundStyle(.orange) }
            }
            Section {
                Button(showAdvanced ? "Hide advanced source options" : "Advanced: source JSON") { showAdvanced.toggle() }
                    .accessibilityIdentifier("deployment-advanced")
            }
            if showAdvanced {
                Section("Advanced sources") {
                    Text("Import endpoint and field mappings. Saved only on this device. Include credential references only; enter secrets in Source credentials.")
                    #if os(tvOS)
                    TextField("Source JSON", text: $draft).autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("deployment-json")
                    #else
                    TextEditor(text: $draft).font(.system(.body, design: .monospaced)).frame(minHeight: 280).accessibilityIdentifier("deployment-json")
                    #endif
                    Button("Save sources") {
                        let data = Data(draft.utf8), generation = expectedGeneration
                        Task { if await connections.replaceDeployment(data, deployment: store, expectedGeneration: generation) { dismiss() } }
                    }.accessibilityIdentifier("deployment-apply").disabled(!initialized || staleJSON)
                    Button("Remove sources") { removalGeneration = expectedGeneration; confirmRemoval = true }
                        .accessibilityIdentifier("deployment-remove").disabled(!initialized || staleJSON)
                }
            }
            if staleJSON {
                Section("Source draft") {
                    Text("Saved sources changed while this draft was open. Your JSON edits are still here. Reload the saved sources before replacing them.")
                        .accessibilityIdentifier("deployment-stale-draft")
                }
            }
            Section {
                Button("Reload saved sources") { confirmReload = true }.accessibilityIdentifier("deployment-reload")
            }
            if let error = connections.error { Section("Source status") { Text(error).foregroundStyle(.orange).accessibilityIdentifier("deployment-save-error") } }
            Section {
                Button("Close") { dismiss() }.accessibilityIdentifier("deployment-close")
            }
        }
        .editorTitle(String(localized: "Source configuration"))
        .alert("Remove saved sources?", isPresented: $confirmRemoval) {
            Button("Remove sources", role: .destructive) {
                if let data = try? DeploymentConfiguration.empty.encoded() {
                    let generation = removalGeneration
                    Task { if await connections.replaceDeployment(data, deployment: store, expectedGeneration: generation) { store.reset(); dismiss() } }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: { Text("This removes operational sources and the Homepage board endpoint from this device. Your dashboard layout and computer sign-in stay unchanged.") }
        .alert("Reload saved sources?", isPresented: $confirmReload) {
            Button("Reload saved sources", role: .destructive) { refreshDrafts(discardEdits: true) }
            Button("Cancel", role: .cancel) { }
        } message: { Text("This replaces your unsaved source JSON and board endpoint entries with the saved values.") }
        .onAppear { refreshDrafts() }
        .onChange(of: store.generation) { _, _ in refreshDrafts() }
        .disabled(connections.working)
        .background(.background)
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 540)
        #endif
    }
    private func refreshDrafts(discardEdits: Bool = false) {
        if !initialized || discardEdits || draft == savedJSON {
            draft = String(data: (try? store.configuration.encoded()) ?? Data(), encoding: .utf8) ?? ""
            savedJSON = draft
            expectedGeneration = store.generation
        }
        if !initialized || discardEdits || boardURL == savedBoardText {
            capturedBoardURL = store.configuration.boardURL
            boardURL = capturedBoardURL?.absoluteString ?? ""
            savedBoardText = boardURL
        }
        initialized = true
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
        }.foregroundStyle(.primary).editorTitle(String(localized: "Import coverage"))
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
