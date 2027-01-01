import SwiftUI

struct ConfigurationView: View {
    @Environment(\.capabilityPolicy) private var policy
    @Environment(\.locale) private var locale
    let store: ConfigurationStore
    let deployment: DeploymentStore
    let connections: SourceConnectionCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
    @State private var draft = ""
    @State private var initializedDraft = false
    @State private var refreshDraftAfterMetrics = false
    @State private var showAdvanced = false
    @State private var showSources = false
    @State private var showHostMetrics = false
    @State private var url = ""
    @State private var homepageLoading = false
    @State private var homepagePreview: UUID?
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
        Form {
            Section {
                Text("Make this screen yours. Adjust the current layout, connect sources, or preview a dashboard before using it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                #if os(tvOS)
                Text("Saved layout: \(store.configuration.title)").font(.headline)
                    .accessibilityIdentifier("configuration-saved-title")
                #else
                LabeledContent("Saved layout") {
                    Text(store.configuration.title)
                        .accessibilityIdentifier("configuration-saved-title")
                }
                #endif
                Text("^[\(store.configuration.cards.count) card](inflect: true) • ^[\(deployment.configuration.sources.count) configured source](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                // The tvOS title sits directly above this section.
                #if !os(tvOS)
                Text("Dashboard setup")
                #endif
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
                if DashboardSettingsCatalog.allowsHomepageConfiguration(for: policy) {
                    Button("Configure sources") { showSources = true }
                        .accessibilityIdentifier("configuration-sources")
                        .disabled(busy)
                }
            } header: {
                Text("Layout & sources")
            } footer: {
                if store.configuration.importEvidence != nil {
                    Text("The saved source snapshot records the import, including unsupported content. Later layout edits do not rewrite that original evidence.")
                }
            }

            Section {
                configurationURLField
                    .submitLabel(.go)
                    .onSubmit { previewConfigurationURL() }
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("configuration-url")
                    .disabled(busy)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                Button("Preview configuration URL") {
                    previewConfigurationURL()
                }
                .disabled(busy || url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("configuration-preview")
                if DashboardSettingsCatalog.allowsHomepageConfiguration(for: policy) {
                    Button("Preview current Homepage") { previewHomepage() }
                        .disabled(busy || deployment.configuration.boardURL == nil)
                        .accessibilityIdentifier("configuration-homepage")
                }
            } header: {
                Text("Import a dashboard")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enter a configuration URL from your dashboard administrator. Previewing leaves your saved layout unchanged.")
                    Text("Use HTTPS without a login, query, or fragment. Redirects are not accepted. This URL is not saved.")
                    if DashboardSettingsCatalog.allowsHomepageConfiguration(for: policy), deployment.configuration.boardURL == nil {
                        Text("To import Homepage, first add its board endpoint in Configure sources.")
                    }
                }
            }

            if candidate != nil || inventory != nil {
                Section {
                    #if os(tvOS)
                    Text(previewTitle).font(.headline)
                        .accessibilityIdentifier("configuration-preview-title")
                    previewSummary
                    #else
                    previewSummary
                        .accessibilityIdentifier("configuration-preview-title")
                    #endif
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
                } header: {
                    #if !os(tvOS)
                    Text(previewTitle)
                    #endif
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
                    #if os(tvOS)
                    TextField("Configuration or Homarr board JSON", text: $draft)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    #else
                    TextEditor(text: $draft)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 220)
                        .accessibilityLabel("Configuration JSON")
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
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
                    if DashboardSettingsCatalog.allowsExampleBoard(for: policy) {
                        Button("Example board") {
                            replacement = .showcase
                            replacementTarget = store.importConfirmation(sourceGeneration: UInt64(deployment.generation), authorizationRevision: connections.revision)
                            confirmReplacement = true
                        }
                        .accessibilityIdentifier("configuration-example")
                    }
                } header: {
                    Text("Advanced sources")
                } footer: {
                    Text(DashboardSettingsCatalog.allowsExampleBoard(for: policy)
                        ? "The example board contains demo data. Reset and Example board replace only the saved layout after confirmation."
                        : "Reset replaces only the saved layout after confirmation.")
                }
                .disabled(busy)
            }
            #if os(tvOS)
            Section {
                Button("Close") { closeView() }.accessibilityIdentifier("configuration-close")
            }
            #endif
        }
        .formStyle(.grouped)
        .configurationReadableWidth()
        .editorTitle(String(localized: "Dashboard setup", locale: locale))
        #if os(tvOS)
        .background(.background)
        #else
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { closeView() } label: { EditorBarLabel("Close", systemImage: "xmark") }
                    .accessibilityIdentifier("configuration-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
        }
        #endif
        .editorPresentation(isPresented: $showSources) { NavigationStack { DeploymentView(store: deployment, connections: connections) } }
        .editorPresentation(isPresented: $showHostMetrics, onDismiss: {
            if refreshDraftAfterMetrics { updateDraft() }
        }) { NavigationStack { HostMetricVisibilityView(store: store) } }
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
            download?.cancel()
            initializedDraft = false
            draft = ""
            url = ""
            candidate = nil
            inventory = nil
            sourceBaseline = nil
            importTarget = nil
            homepageLoading = false
        }
    }
    private func previewConfigurationURL() {
        guard !busy, !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        candidate = nil; inventory = nil; homepageError = nil; importError = nil
        captureImportTarget()
        download = Task {
            let result = await store.load(from: url)
            if !Task.isCancelled { candidate = result; importError = store.error }
        }
    }
    private var previewTitle: LocalizedStringKey {
        inventory == nil ? "Ready to use: \(candidate?.title ?? "Dashboard")" : "Homepage source inventory"
    }
    @ViewBuilder private var previewSummary: some View {
        if let inventory {
            Text("Source cards: \(inventory.cards.count) • Select up to 32 • Layout settings unavailable")
        } else if let candidate {
            Text("\(candidate.cards.count) cards • \(candidate.columns) columns")
        }
    }
    @ViewBuilder private var configurationURLField: some View {
        #if os(tvOS)
        TextField("HTTPS configuration URL", text: $url)
        #else
        TextField("HTTPS configuration URL", text: $url, prompt: Text("https://example.com/miradita.json"))
        #endif
    }
    private func previewHomepage() {
        candidate = nil; inventory = nil; homepageLoading = true; homepageError = nil; importError = nil
        captureImportTarget()
        let generation = deployment.generation
        let connectionRevision = connections.revision
        let preview = UUID()
        homepagePreview = preview
        download = Task {
            // A cancelled earlier preview finishing late must not end this one's loading state.
            defer { if homepagePreview == preview { homepageLoading = false } }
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
    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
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

private extension View {
    /// Long-form setup content keeps a readable measure on iPad and iPhone Duo
    /// instead of stretching edge to edge; tvOS keeps its 10-foot full width.
    @ViewBuilder func configurationReadableWidth() -> some View {
        #if os(tvOS)
        self
        #else
        frame(maxWidth: 720)
        #endif
    }
}

struct DeploymentView: View {
    let store: DeploymentStore
    let connections: SourceConnectionCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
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
    @State private var saveError: String?
    /// A refused board address, shown beside its field; the Source status section is a screen away.
    @State private var boardError: String?
    #if os(macOS)
    @FocusState private var boardURLFocused: Bool
    #endif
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
        #if os(macOS)
        // AppKit focuses the first text field of a pushed screen and scrolls to it,
        // which opens this one past the saved sources. Hand focus back and start at the top.
        ScrollViewReader { proxy in
            form.task {
                try? await Task.sleep(for: .milliseconds(150))
                boardURLFocused = false
                // Slightly below the top edge, so the section header stays visible.
                proxy.scrollTo("saved-sources-top", anchor: UnitPoint(x: 0.5, y: 0.1))
            }
        }
        #else
        form
        #endif
    }
    private var form: some View {
        Form {
            Section("Saved sources") {
                if store.configuration.sources.isEmpty {
                    Text("No operational sources configured. Computer sign-in is available in Settings → Beszel sign-in.")
                        .id("saved-sources-top")
                }
                ForEach(store.configuration.sources) { source in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(source.title).font(.headline)
                        Text(sourceType(source.presentation)).foregroundStyle(.secondary)
                        // Tells apart sources that share a title, and shows which one is failing.
                        Text(verbatim: source.endpoint.absoluteString)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("saved-source-" + source.id)
                    .id(source.id == store.configuration.sources.first?.id ? "saved-sources-top" : source.id)
                }
            }
            Section("Authentication") {
                NavigationLink("Source credentials") { SourceConnectionSettingsView(deployment: store, connections: connections) }
                    .accessibilityIdentifier("deployment-source-credentials")
            }
            Section("Homepage board endpoint") {
                Text("Enter the endpoint that returns your Homepage board. Saving keeps existing sources and field mappings. Leave it blank to remove only the board address.")
                TextField("Board endpoint URL", text: $boardURL).autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { saveBoardEndpoint() }
                    .accessibilityIdentifier("deployment-board-url")
                    #if os(macOS)
                    .focused($boardURLFocused)
                    #endif
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                if let error = boardError { Text(error).foregroundStyle(.orange).accessibilityIdentifier("deployment-board-error") }
                Text("Use HTTP or HTTPS without embedded credentials. HTTP is unencrypted; enter credentials separately in Source credentials.").font(.caption).foregroundStyle(.secondary)
                Button("Save board endpoint") {
                    saveBoardEndpoint()
                }
                    .accessibilityIdentifier("deployment-save-board-url")
                    .disabled(!initialized)
                if let error = store.error, error != saveError, error != boardError { Text(error).foregroundStyle(.orange) }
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
                    TextEditor(text: $draft)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 280)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .accessibilityIdentifier("deployment-json")
                    #endif
                    Button("Save sources") {
                        let data = Data(draft.utf8), generation = expectedGeneration
                        saveError = nil
                        Task {
                            if await connections.replaceDeployment(data, deployment: store, expectedGeneration: generation) { closeView() }
                            else { saveError = connections.error }
                        }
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
            if let error = saveError { Section("Source status") { Text(error).foregroundStyle(.orange).accessibilityIdentifier("deployment-save-error") } }
            #if os(tvOS)
            Section {
                Button("Close") { closeView() }.accessibilityIdentifier("deployment-close")
            }
            #endif
        }
        .formStyle(.grouped)
        .configurationReadableWidth()
        .editorTitle(String(localized: "Source configuration"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { closeView() } label: { EditorBarLabel("Close", systemImage: "xmark") }
                    .accessibilityIdentifier("deployment-close")
                    .disabled(connections.working)
            }
        }
        #endif
        .alert("Remove saved sources?", isPresented: $confirmRemoval) {
            Button("Remove sources", role: .destructive) {
                if let data = try? DeploymentConfiguration.empty.encoded() {
                    let generation = removalGeneration
                    saveError = nil
                    Task {
                        if await connections.replaceDeployment(data, deployment: store, expectedGeneration: generation) { store.reset(); closeView() }
                        else { saveError = connections.error }
                    }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: { Text("This removes operational sources and the Homepage board endpoint from this device. Your dashboard layout and computer sign-in stay unchanged.") }
        .alert("Reload saved sources?", isPresented: $confirmReload) {
            Button("Reload saved sources", role: .destructive) { saveError = nil; boardError = nil; refreshDrafts(discardEdits: true) }
            Button("Cancel", role: .cancel) { }
        } message: { Text("This replaces your unsaved source JSON and board endpoint entries with the saved values.") }
        .onAppear { refreshDrafts() }
        .onChange(of: store.generation) { _, _ in refreshDrafts() }
        .disabled(connections.working)
        .background(.background)
    }
    private func saveBoardEndpoint() {
        guard initialized, !connections.working else { return }
        let text = boardURL, expectedBoard = capturedBoardURL
        saveError = nil
        boardError = nil
        Task {
            if await connections.saveBoardURL(text, expectedBoardURL: expectedBoard, deployment: store) { closeView() }
            else { boardError = connections.error }
        }
    }
    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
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
            #if os(tvOS)
            Button("Done") { dismiss() }.accessibilityIdentifier("import-report-close")
            #endif
        }
        .foregroundStyle(.primary)
        .configurationReadableWidth()
        .editorTitle(String(localized: "Import coverage"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { EditorBarLabel("Done", systemImage: "checkmark") }
                    .accessibilityIdentifier("import-report-close")
            }
        }
        #endif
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
