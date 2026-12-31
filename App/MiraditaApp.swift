#if AUTH_ACCEPTANCE
import Darwin
#endif
import SwiftUI
import Charts

#if os(macOS)
private extension Notification.Name {
    static let miraditaRefreshCommand = Notification.Name("local.miradita.command.refresh")
    static let miraditaSettingsCommand = Notification.Name("local.miradita.command.settings")
}
#endif

/// The data behind the window and, on the Mac, the menu bar. One instance, so nothing is fetched twice.
@MainActor @Observable final class DashboardData {
    static let windowID = "main"
    #if DEBUG
    let store = DashboardStore(provider: ScreenshotScene.current?.provider ?? FixtureProvider(scenario: .atLaunch, now: Date()))
    #else
    let store = DashboardStore(provider: FixtureProvider(scenario: .atLaunch, now: Date()))
    #endif
    let operational: OperationalStore
    let session = BeszelSessionCoordinator(store: KeychainSessionTokenStore(synchronizable: DashboardSyncPolicy.keychainSyncEnabled(policy: .current, preferenceEnabled: UserDefaults.standard.bool(forKey: DashboardSyncPolicy.keychainSyncPreferenceKey))))
    var activeSourceIdentity = ""
    var restoringSession = true
    var didRestoreSession = false
    var activeSessionRevision: Int?
    var scenario = DemoScenario.atLaunch
    #if DEBUG
    var selectedServer = ServerAddress.previewAddress(arguments: ProcessInfo.processInfo.arguments)
    #else
    var selectedServer: ServerAddress?
    #endif
    let policy: CapabilityPolicy
    let configuration: ConfigurationStore
    let deployment: DeploymentStore

    init(policy: CapabilityPolicy, sourceConnections: SourceConnectionCoordinator, deployment: DeploymentStore, configuration: ConfigurationStore) {
        self.policy = policy
        self.deployment = deployment
        self.configuration = configuration
        operational = OperationalStore(provider: OperationalClient(authorization: sourceConnections.authorization))
    }

    /// Only sources that a card shows are read.
    var liveSources: [OperationalSource] {
        configuration.configuration.cards.compactMap { card in
            guard configuration.ownedLayout.ownership.missingSourceCards[card.id] == nil else { return nil }
            let source = deployment.configuration.source(id: card.binding.source)
            return policy.resolve(card: card, source: source) == nil ? source : nil
        }
    }

    private var attentionSources: [AttentionSource] {
        guard policy.allows(.homepage) else { return [] }
        let shown = Set(liveSources.map(\.id))
        return deployment.configuration.sources.filter { shown.contains($0.id) }.map {
            AttentionSource(id: $0.id, title: $0.title, snapshot: operational.snapshots[$0.id])
        }
    }

    func attentionReport(at now: Date) -> AttentionReport {
        Attention.evaluate(AttentionInput(
            hosts: store.hosts,
            hostsLoaded: store.lastSuccess != nil,
            hostsInterrupted: store.error != nil,
            alerts: store.alerts,
            alertsLoaded: store.alertsLoaded,
            alertsUnavailable: store.alertsUnavailable,
            sources: attentionSources,
            hostsAsOf: store.isDemo ? store.startedAt : nil
        ), now: now)
    }

    #if os(macOS)
    var settingsRequested = false
    private(set) var openWindows = 0
    private var windowlessPolling: Task<Void, Never>?

    func menuBarSummary(at now: Date, locale: Locale) -> MenuBarSummary {
        MenuBarSummary(report: attentionReport(at: now), hosts: store.hosts, sources: attentionSources,
                       needsSignIn: store.needsSignIn,
                       now: store.isDemo ? store.startedAt : now, locale: locale)
    }

    func windowOpened() {
        openWindows += 1
        windowlessPolling?.cancel()
        windowlessPolling = nil
    }

    /// The window runs the polling loops while it is open. With none open, the same stores keep
    /// going for the menu bar.
    func windowClosed() {
        openWindows = max(0, openWindows - 1)
        let menuBar = UserDefaults.standard.object(forKey: MiraditaMenuBar.preferenceKey) as? Bool ?? true
        guard openWindows == 0, menuBar, windowlessPolling == nil else { return }
        let store = store, operational = operational, sources = liveSources, hosts = policy.allows(.beszel)
        windowlessPolling = Task {
            async let computers: Void = hosts ? store.poll() : ()
            async let summaries: Void = operational.poll(sources: sources)
            _ = await (computers, summaries)
        }
    }

    func refresh() {
        Task {
            async let computers: Void = policy.allows(.beszel) ? store.refresh() : ()
            async let summaries: Void = operational.refresh(sources: liveSources)
            _ = await (computers, summaries)
        }
    }
    #endif
}

@main struct MiraditaApp: App {
    private static var keychainSyncEnabled: Bool {
        DashboardSyncPolicy.keychainSyncEnabled(
            policy: .current,
            preferenceEnabled: UserDefaults.standard.bool(forKey: DashboardSyncPolicy.keychainSyncPreferenceKey)
        )
    }
    @State private var sourceConnections: SourceConnectionCoordinator
    @State private var deployment: DeploymentStore
    @State private var configuration: ConfigurationStore
    @State private var data: DashboardData

    init() {
        let connections = SourceConnectionCoordinator(store: KeychainSourceCredentialStore(synchronizable: Self.keychainSyncEnabled))
        let deployment = DeploymentStore()
        let configuration = ConfigurationStore()
        _sourceConnections = State(initialValue: connections)
        _deployment = State(initialValue: deployment)
        _configuration = State(initialValue: configuration)
        _data = State(initialValue: DashboardData(policy: .current, sourceConnections: connections, deployment: deployment, configuration: configuration))
    }
    #if DEBUG
    static var screenshotAppearance: ColorScheme? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--screenshot-appearance"),
              arguments.indices.contains(flag + 1) else { return nil }
        switch arguments[flag + 1] {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
    #endif
    var body: some Scene {
        WindowGroup(id: DashboardData.windowID) {
            DashboardView(sourceConnections: sourceConnections, deployment: deployment, configuration: configuration, data: data)
                #if DEBUG
                .preferredColorScheme(Self.screenshotAppearance)
                .transformEnvironment(\.layoutDirection) { direction in
                    if ProcessInfo.processInfo.arguments.contains("--preview-rtl") { direction = .rightToLeft }
                }
                #endif
                #if os(macOS)
                .frame(minWidth: 720, minHeight: 540)
                #endif
        }
        #if os(macOS)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1120, height: 760)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .commands {
            // One dashboard window, so one set of polling loops over the shared stores.
            // Close stays here: an empty group would remove the File menu and Cmd-W with it.
            CommandGroup(replacing: .newItem) {
                Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NotificationCenter.default.post(name: .miraditaSettingsCommand, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("Dashboard") {
                Button("Refresh Now") {
                    NotificationCenter.default.post(name: .miraditaRefreshCommand, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        #endif
        #if os(macOS)
        MiraditaMenuBar(data: data)
        #endif
    }
}
/// Reports saved changes to sync. It draws nothing: status and controls live in Settings.
private struct DashboardSyncLifecycle: ViewModifier {
    let sync: DashboardSyncEngine
    let configuration: ConfigurationStore
    let deployment: DeploymentStore
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { sync.start() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { sync.refresh() }
            }
            .onChange(of: configuration.layouts) { _, _ in sync.localConfigurationDidChange() }
            .onChange(of: deployment.generation) { _, _ in sync.localConfigurationDidChange() }
    }
}
struct DashboardView: View {
    private let policy: CapabilityPolicy
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.locale) private var locale
    let configuration: ConfigurationStore
    let sourceConnections: SourceConnectionCoordinator
    let deployment: DeploymentStore
    @State private var sync: DashboardSyncEngine
    @State private var data: DashboardData
    private var store: DashboardStore { data.store }
    private var operational: OperationalStore { data.operational }
    private var session: BeszelSessionCoordinator { data.session }
    private var activeSourceIdentity: String {
        get { data.activeSourceIdentity }
        nonmutating set { data.activeSourceIdentity = newValue }
    }
    private var restoringSession: Bool {
        get { data.restoringSession }
        nonmutating set { data.restoringSession = newValue }
    }
    private var didRestoreSession: Bool {
        get { data.didRestoreSession }
        nonmutating set { data.didRestoreSession = newValue }
    }
    private var activeSessionRevision: Int? {
        get { data.activeSessionRevision }
        nonmutating set { data.activeSessionRevision = newValue }
    }
    private var selectedServer: ServerAddress? {
        get { data.selectedServer }
        nonmutating set { data.selectedServer = newValue }
    }
    private var scenario: DemoScenario {
        get { data.scenario }
        nonmutating set { data.scenario = newValue }
    }
    @State private var previewError: String?
    @State private var viewMode: DashboardViewMode = .view
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var showLayout = false
    @State private var showSettings = false
    @State private var dashboardVisible = true
    @State private var contentWidth: CGFloat = 800
    @State private var contentHeight: CGFloat = 900
    @State private var foldMetrics = DashboardFoldMetrics()
    @State private var fixtureTime = Date()
    @State private var showConnection = false
    @AppStorage("beszel.selected-server.v1") private var savedServerOrigin = ""
    /// Someone signed in here and has not chosen "Disconnect and forget" since. Holds no account details.
    @AppStorage("beszel.has-signed-in.v1") private var hasSignedIn = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    init(policy: CapabilityPolicy = .current, sourceConnections: SourceConnectionCoordinator, deployment: DeploymentStore, configuration: ConfigurationStore, data: DashboardData? = nil) {
        _data = State(initialValue: data ?? DashboardData(policy: policy, sourceConnections: sourceConnections, deployment: deployment, configuration: configuration))
        self.policy = policy
        self.sourceConnections = sourceConnections
        self.deployment = deployment
        self.configuration = configuration
        _sync = State(initialValue: DashboardSyncEngine.live(
            policy: policy, configuration: configuration, deployment: deployment,
            deviceName: { SyncHistorySettingsView.currentDeviceName }
        ))
    }
    @State private var screenPage = 0
    #if os(macOS)
    private enum MacSidebarItem: Hashable {
        case dashboard
        case attention
        case host(String)
    }
    @State private var selectedSidebarItem: MacSidebarItem? = .dashboard
    @Environment(\.controlActiveState) private var controlActiveState
    #endif
    #if os(iOS)
    private enum MobileTab: Hashable {
        case dashboard
        case attention
        case computers
    }
    @State private var selectedMobileTab: MobileTab = .dashboard
    #endif

    var body: some View {
        let viewPolicy = dashboardViewPolicy
        rootNavigation
        #if os(macOS)
        .onAppear { data.windowOpened() }
        .onDisappear { data.windowClosed() }
        .onChange(of: data.settingsRequested, initial: true) { _, requested in
            guard requested else { return }
            data.settingsRequested = false
            showSettings = true
        }
        #endif
        .modifier(DashboardSyncLifecycle(sync: sync, configuration: configuration, deployment: deployment))
        #if os(macOS)
        // Menu commands are app-wide notifications; only the key window acts on them.
        .onReceive(NotificationCenter.default.publisher(for: .miraditaRefreshCommand)) { _ in
            if controlActiveState == .key { refreshAll() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .miraditaSettingsCommand)) { _ in
            if controlActiveState == .key { showSettings = true }
        }
        #endif
        .editorPresentation(isPresented: $showLayout) { NavigationStack { DashboardLayoutEditor(store: configuration, hosts: store.hosts, sources: deployment.configuration.sources, snapshots: layoutSnapshots, policy: policy, cardContent: editingFace) } }
        .editorPresentation(isPresented: $showSettings) {
            DashboardSettingsView(policy: policy,
                connectionSummary: session.client == nil ? "Not connected" : "Connected",
                canForgetSession: session.client != nil || session.canRetryRestore || session.error != nil || hasSignedIn,
                connectionBusy: restoringSession || session.working,
                isRefreshing: store.loading || operational.loading,
                lastHostRefresh: store.lastSuccess,
                refresh: refreshAll,
                disconnect: { Task { await session.disconnect() } },
                selectScenario: demoSelection,
                destination: settingsDestination)
        }
        .editorPresentation(isPresented: $showConnection) {
            NavigationStack {
                ConnectionView(server: selectedServer, session: session) { server in
                    selectedServer = server
                    savedServerOrigin = server.url.absoluteString
                    synchronizeSession()
                }
            }
        }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("--present-connection-sheet") {
                showConnection = true
            }
        }
        #endif
        #if os(tvOS)
        .modifier(DashboardIdlePolicy(enabled: viewPolicy.preventsIdleSleep))
        .onExitCommand(perform: viewPolicy.handlesRootExitCommand ? {
            viewMode = viewPolicy.toggledOnExit
        } : nil)
        #endif
        .environment(\.capabilityPolicy, policy)
        .onChange(of: session.revision) { _, _ in synchronizeSession() }
        .onChange(of: scenePhase) { _, phase in
            guard policy.allows(.beszel), phase == .active, didRestoreSession, !showConnection, !showSettings,
                  session.client == nil, !session.working, session.canRetryRestore else { return }
            Task {
                restoringSession = true
                await session.restore()
                synchronizeSession()
                restoringSession = false
            }
        }
        .onChange(of: store.needsSignIn) { _, needsSignIn in
            if needsSignIn { Task { await session.handleAuthenticationFailure() } }
        }
        .onChange(of: store.lastSuccess) { _, success in
            if success != nil && !store.isDemo { session.handleSuccessfulFetch() }
        }
        .task {
            if !didRestoreSession {
                didRestoreSession = true
                if selectedServer == nil { selectedServer = try? ServerAddress(savedServerOrigin) }
                if policy.allows(.beszel) {
                    await session.restore()
                    synchronizeSession()
                }
                restoringSession = false
            }
            #if DEBUG
            if let scene = ScreenshotScene.current {
                if let data = try? scene.configuration.encoded() { configuration.apply(data) }
                #if os(iOS)
                if scene == .attention { selectedMobileTab = .attention }
                #elseif os(macOS)
                if scene == .attention { selectedSidebarItem = .attention }
                #endif
                await refreshHosts()
                #if os(macOS)
                await ScreenshotScene.captureOffscreenIfRequested()
                #endif
            }
            if policy.allows(.homepage), ProcessInfo.processInfo.arguments.contains("--import-homepage"), deployment.configuration.boardURL != nil {
                do {
                    let board = try await sourceConnections.client.fetchConfiguredBoard(deployment: deployment.configuration)
                    if let data = try? board.encoded() { configuration.apply(data) }
                } catch { previewError = String(localized: "Could not import the configured board. Open Settings → Import & configuration to retry.", locale: locale) }
            }
            #endif
        }
        .task(id: "\(sourceConnections.revision)-\(deployment.generation)-\(liveSources.map(\.rawValue).joined(separator: ","))-\(isPollingActive)") {
            let identity = "\(sourceConnections.revision)-\(deployment.generation)-\(liveSources.map(\.rawValue).joined(separator: ","))"
            if activeSourceIdentity != identity {
                operational.reset()
                activeSourceIdentity = identity
            }
            guard isPollingActive else { return }
            await operational.poll(sources: liveSources)
        }
        .task(id: "\(store.generation)-\(isPollingActive)-\(awaitingRealComputers)") {
            guard isPollingActive, !awaitingRealComputers else { return }
            guard policy.allows(.beszel) else { return }
            await store.poll()
        }
    }

    @ViewBuilder private var rootNavigation: some View {
        #if DEBUG
        if ScreenshotScene.current == .metrics, let first = store.hosts.first {
            NavigationStack { HostMetricsDetail(host: first, isDemo: false) }
        } else if ScreenshotScene.current == .host, let first = store.hosts.first {
            NavigationStack { HostDetailView(store: store, hostID: first.id) }
        } else {
            standardRootNavigation
        }
        #else
        standardRootNavigation
        #endif
    }

    @ViewBuilder private var standardRootNavigation: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: $selectedSidebarItem) {
                Section("Overview") {
                    Label(configuration.configuration.title, systemImage: "square.grid.2x2")
                        .tag(MacSidebarItem.dashboard)
                    Label("Attention", systemImage: "bell")
                        .badge(attentionReport(at: Date()).active.count)
                        .tag(MacSidebarItem.attention)
                        .accessibilityIdentifier("sidebar-attention")
                }
                if !store.hosts.isEmpty {
                    Section("Computers") {
                        ForEach(store.hosts) { host in
                            let healthy = host.state == .up && !host.isStale(at: fixtureTime) && store.error == nil
                            HStack(spacing: 8) {
                                // Shape as well as colour, so status survives colour blindness and VoiceOver.
                                Image(systemName: host.state == .up && !healthy ? "exclamationmark.triangle.fill" : host.state.systemImage)
                                    .imageScale(.small)
                                    .foregroundStyle(healthy ? Color.green : host.state == .paused ? .secondary : .orange)
                                    .accessibilityLabel(host.state == .up && !healthy ? Text("Last known measurements") : Text(host.state.title(locale: locale)))
                                Text(host.name)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(MetricFormatting.percent(host.cpu, locale: locale))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .tag(MacSidebarItem.host(host.id))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            NavigationStack {
                Group {
                    switch selectedSidebarItem ?? .dashboard {
                    case .dashboard:
                        dashboardScrollContent
                    case .attention:
                        attentionList
                    case .host(let hostID):
                        HostDetailView(store: store, hostID: hostID)
                    }
                }
                .dashboardViewMode($viewMode, policy: dashboardViewPolicy, openLayout: { showLayout = true }) { showSettings = true }
            }
        }
        #elseif os(iOS)
        if #available(iOS 18.0, *) {
            TabView(selection: $selectedMobileTab) {
                Tab("Dashboard", systemImage: "square.grid.2x2", value: MobileTab.dashboard) {
                    NavigationStack {
                        dashboardScrollContent
                            .dashboardViewMode($viewMode, policy: dashboardViewPolicy, openLayout: { showLayout = true }) { showSettings = true }
                    }
                }
                Tab("Attention", systemImage: "bell", value: MobileTab.attention) {
                    NavigationStack { attentionList }
                }
                .badge(attentionReport(at: Date()).active.count)
                // iOS 26 no longer reads a tab badge out as the tab's value, so VoiceOver needs it set here.
                .accessibilityValue("\(attentionReport(at: Date()).active.count) items", isEnabled: !attentionReport(at: Date()).active.isEmpty)
                Tab("Computers", systemImage: "desktopcomputer", value: MobileTab.computers) {
                    mobileComputers
                }
            }
            .modifier(SidebarAdaptableTabBarModifier())
        } else {
            TabView(selection: $selectedMobileTab) {
                NavigationStack {
                    dashboardScrollContent
                        .dashboardViewMode($viewMode, policy: dashboardViewPolicy, openLayout: { showLayout = true }) { showSettings = true }
                }
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2") }
                .tag(MobileTab.dashboard)

                NavigationStack { attentionList }
                    .tabItem { Label("Attention", systemImage: "bell") }
                    .badge(attentionReport(at: Date()).active.count)
                    .tag(MobileTab.attention)

                mobileComputers
                    .tabItem { Label("Computers", systemImage: "desktopcomputer") }
                    .tag(MobileTab.computers)
            }
        }
        #else
        NavigationStack {
            dashboardScrollContent
                .dashboardViewMode($viewMode, policy: dashboardViewPolicy, openLayout: { showLayout = true }) { showSettings = true }
        }
        #endif
    }

    #if os(iOS)
    /// Says why there are no computers before handing the list to the split view.
    @ViewBuilder private var mobileComputers: some View {
        if store.hosts.isEmpty && (store.needsSignIn || awaitingRealComputers) {
            NavigationStack {
                Group {
                    if store.needsSignIn {
                        ContentUnavailableView {
                            Label("Sign in to see your computers", systemImage: "exclamationmark.lock.fill")
                        } actions: {
                            Button("Sign in again") { showConnection = true }.accessibilityIdentifier("computers-sign-in-again")
                        }
                    } else {
                        ProgressView("Restoring saved sign-in…")
                    }
                }
                .navigationTitle("Computers")
            }
        } else {
            MobileComputersSplitView(store: store, refresh: refreshAllAndWait)
        }
    }
    #endif

    private var dashboardScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let error = session.error {
                    statusNoticeBanner(
                        message: error,
                        systemImage: "exclamationmark.lock.fill",
                        identifier: "session-error",
                        actionTitle: "Connection settings",
                        actionIdentifier: "session-settings"
                    ) {
                        showSettings = true
                    }
                }
                if let error = configuration.error {
                    let route = DashboardFailureRoute.storedConfigurationFailureRoute(hasError: true)
                    statusNoticeBanner(
                        message: error,
                        systemImage: "exclamationmark.triangle.fill",
                        identifier: "dashboard-configuration-error",
                        actionTitle: route == .openSettings ? "Open Settings" : nil,
                        actionIdentifier: "dashboard-configuration-settings"
                    ) {
                        showSettings = true
                    }
                }
                if let error = deployment.error {
                    let route = DashboardFailureRoute.storedConfigurationFailureRoute(hasError: true)
                    statusNoticeBanner(
                        message: error,
                        systemImage: "exclamationmark.triangle.fill",
                        identifier: "dashboard-deployment-error",
                        actionTitle: route == .openSettings ? "Open Settings" : nil,
                        actionIdentifier: "dashboard-deployment-settings"
                    ) {
                        showSettings = true
                    }
                }
                if let previewError {
                    statusNoticeBanner(
                        message: previewError,
                        systemImage: "exclamationmark.triangle.fill",
                        actionTitle: "Open Settings",
                        actionIdentifier: "dashboard-preview-settings"
                    ) {
                        showSettings = true
                    }
                }
                if hasHostCards, let error = store.error {
                    let route = DashboardFailureRoute.hostFailureRoute(hasError: true, needsSignIn: store.needsSignIn)
                    statusNoticeBanner(
                        message: error,
                        subtitle: store.hosts.isEmpty ? nil : String(localized: "Showing last known values — connection interrupted", locale: locale),
                        systemImage: "exclamationmark.triangle.fill",
                        identifier: "dashboard-host-error",
                        actionTitle: route == .signInAgain ? "Sign in again" : route == .openSettings ? "Connection settings" : nil,
                        actionIdentifier: route == .signInAgain ? "hosts-sign-in-again" : "hosts-connection-settings"
                    ) {
                        if route == .signInAgain {
                            showConnection = true
                        } else {
                            showSettings = true
                        }
                    }
                }
                if hasHostCards && !store.loading && !awaitingRealComputers && store.error == nil && store.hosts.isEmpty {
                    ContentUnavailableView("No hosts visible", systemImage: "desktopcomputer", description: Text(store.isDemo ? String(localized: "This demo scene contains no computers. Choose Healthy to restore sample metrics.", locale: locale) : String(localized: "Check that this Beszel account has access to your hosts.", locale: locale)))
                }
                let attention = attentionReport(at: Date())
                if !attention.active.isEmpty {
                    AttentionStrip(report: attention) { attentionList }
                        .environment(\.dashboardCardsInteractive, dashboardCardsInteractive)
                }
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    #if os(tvOS)
                    if configuration.configuration.usesScreenPaging && !dynamicTypeSize.isAccessibilitySize {
                        televisionPages(now: context.date)
                    } else {
                    ForEach(configuration.configuration.orderedSections) { section in
                        VStack(alignment: .leading, spacing: 20) {
                            if configuration.configuration.sections != nil { Text(section.title).font(.title2.bold()).accessibilityAddTraits(.isHeader) }
                            let cards = section.cardIDs.compactMap { id in configuration.configuration.cards.first { $0.id == id } }
                            televisionGrid(cards: cards, now: context.date)
                        }
                    }
                    }
                    #else
                    ForEach(configuration.configuration.orderedSections) { section in
                        VStack(alignment: .leading, spacing: 14) {
                            if configuration.configuration.sections != nil { Text(section.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader) }
                            let cards = section.cardIDs.compactMap { id in configuration.configuration.cards.first { $0.id == id } }
                            reflowCards(cards, now: context.date)
                        }
                    }
                    #endif
                }
                .tint(configuration.configuration.resolvedAppearance.accentColor)
                .environment(\.dashboardCardsInteractive, dashboardCardsInteractive)
                .environment(\.dashboardVisualDensity, configuration.configuration.resolvedVisualDensity)
            }
            #if os(tvOS)
            // Native TV safe area supplies top clearance. Keep bottom room
            // for the final card's focus expansion without shifting live rows.
            .padding(.horizontal, DashboardStyle.pagePadding)
            .padding(.bottom, DashboardStyle.pagePadding + 16)
            #else
            .padding(DashboardStyle.pagePadding)
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(tvOS)
        .modifier(PassiveDashboardInteraction(enabled: dashboardViewPolicy.showsPassiveSurface, move: moveScreenPage, pageStatus: configuration.configuration.usesScreenPaging ? "\(min(screenPage, max(0, screenPages.count - 1)) + 1) / \(screenPages.count)" : nil) { viewMode = .edit })
        #endif
        .overlay(alignment: .bottomTrailing) {
            if restoringSession || (store.hosts.isEmpty && store.loading) {
                ProgressView(restoringSession ? "Restoring saved sign-in…" : "Refreshing…")
                    .font(.caption).padding(12).dashboardGlassSurface(in: Capsule())
                    .padding(DashboardStyle.pagePadding)
                    .allowsHitTesting(false).accessibilityIdentifier("dashboard-refresh-status")
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            contentWidth = size.width
            contentHeight = size.height
        }
        #if os(iOS)
        .onGeometryChange(for: DashboardFoldMetrics.self) { proxy in
            DashboardFoldMetrics(reading: proxy, horizontalInset: DashboardStyle.pagePadding)
        } action: { metrics in
            foldMetrics = metrics
        }
        #endif
        .background(DashboardCanvasBackdrop(appearance: configuration.configuration.resolvedAppearance))
        .preferredColorScheme(configuration.configuration.resolvedAppearance.background == .system ? nil : .dark)
        #if !os(tvOS)
        .navigationTitle(configuration.configuration.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .refreshable { await refreshAllAndWait() }
        #endif
        .onAppear { dashboardVisible = true }
        .onDisappear { dashboardVisible = false }
    }

    @ViewBuilder private func statusNoticeBanner(
        message: String,
        subtitle: String? = nil,
        systemImage: String,
        identifier: String? = nil,
        actionTitle: LocalizedStringKey? = nil,
        actionIdentifier: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier(identifier ?? "")
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.callout.weight(.medium))
                    .accessibilityIdentifier(actionIdentifier ?? "")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 0.5)
        }
    }
    private var attentionList: some View { AttentionView(report: { attentionReport(at: $0) }, store: store) }
    private func attentionReport(at now: Date) -> AttentionReport { data.attentionReport(at: now) }
    /// True while a saved session is being restored, so sample computers never appear first.
    private var awaitingRealComputers: Bool { restoringSession && hasSignedIn }
    private var isPollingActive: Bool {
        #if os(macOS)
        scenePhase != .background
        #else
        scenePhase == .active
        #endif
    }
    private var dashboardCardsInteractive: Bool {
        #if os(tvOS)
        dashboardViewPolicy.cardsInteractive
        #else
        true
        #endif
    }
    private var dashboardViewPolicy: DashboardViewEditPolicy {
        DashboardViewEditPolicy(
            mode: viewMode,
            needsSetup: needsSetup,
            voiceOverEnabled: voiceOverEnabled,
            dashboardVisible: dashboardVisible,
            sceneActive: scenePhase == .active,
            modalPresented: showSettings || showConnection || showLayout,
            restoringSession: restoringSession
        )
    }
    private var needsSetup: Bool {
        configuration.configuration.cards.isEmpty ||
        (store.hosts.isEmpty && configuration.configuration.cards.allSatisfy { $0.type == "hosts" })
    }
    private func refreshAll() {
        Task { await refreshAllAndWait() }
    }
    /// Pull-to-refresh keeps its spinner until both sources of data finish. The work runs in its own
    /// task so SwiftUI cancelling the gesture's task cannot discard a half-finished refresh.
    private func refreshAllAndWait() async {
        guard !store.loading, !operational.loading else { return }
        await Task { @MainActor in
            async let hosts: Void = refreshHosts()
            async let summaries: Void = operational.refresh(sources: liveSources)
            _ = await (hosts, summaries)
        }.value
    }
    @ViewBuilder private func settingsDestination(_ route: DashboardSettingsRoute) -> some View {
        switch route {
        case .connection:
            ConnectionView(server: selectedServer, session: session, connected: { server in
                selectedServer = server
                savedServerOrigin = server.url.absoluteString
                synchronizeSession()
            }, retryRestore: {
                Task { await session.restore(); synchronizeSession() }
            })
        case .layout: DashboardLayoutEditor(store: configuration, hosts: store.hosts, sources: deployment.configuration.sources, snapshots: layoutSnapshots, policy: policy, cardContent: editingFace)
        case .layouts: SavedLayoutsView(store: configuration)
        case .metrics: HostMetricVisibilityView(store: configuration)
        case .sources: DeploymentView(store: deployment, connections: sourceConnections)
        case .fields: SourceFieldSettingsView(deployment: deployment, configuration: configuration, snapshots: operational.snapshots)
        case .advanced: ConfigurationView(store: configuration, deployment: deployment, connections: sourceConnections)
        case .syncHistory: SyncHistorySettingsView(sync: sync)
        case .about: AboutPrivacyView()
        case .demo: HealthyDemoView()
        #if DEBUG
        case .developer: WidgetGallery()
        #endif
        }
    }
    private var layoutSnapshots: [String: WidgetSnapshot] {
        DashboardCardSnapshotResolver.layoutSnapshots(
            operationalSnapshots: operational.snapshots,
            configuredSources: deployment.configuration.sources,
            policy: policy,
            fixtureTime: fixtureTime
        )
    }
    @ViewBuilder private func editingFace(_ card: DashboardConfiguration.Card, configuration: DashboardConfiguration) -> some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            if isMissingSource(card.id) {
                ImportedLayoutPresentation(card: card)
            } else if card.type == "hosts", card.binding.source == "beszel", card.binding.hostId == nil, store.hosts.count > 1 {
                DashboardHostGroupSummary(card: card, hosts: store.hosts, isDemo: store.isDemo)
            } else {
                configuredCard(editorPresentationCard(card), now: context.date)
            }
        }.tint(configuration.resolvedAppearance.accentColor)
            .environment(\.dashboardCardsInteractive, false)
            .environment(\.dashboardVisualDensity, configuration.resolvedVisualDensity)
    }
    private func editorPresentationCard(_ card: DashboardConfiguration.Card) -> DashboardConfiguration.Card {
        var presentation = card
        // Legacy cards have intrinsic height in View; the editor's default cell
        // is medium, so use the matching bounded face without changing the draft.
        presentation.size = card.size ?? .medium
        return presentation
    }
    private func refreshHosts() async {
        if policy.allows(.beszel) { await store.refresh() }
    }
    private func synchronizeSession() {
        guard activeSessionRevision != session.revision else { return }
        activeSessionRevision = session.revision
        if let identity = session.identity {
            // This identity came from the authenticated coordinator/Keychain,
            // never from the nonsecret server-selection preference alone.
            selectedServer = try? ServerAddress(identity.origin.absoluteString)
            savedServerOrigin = identity.origin.absoluteString
        }
        // A rejected saved session also proves an earlier sign-in, from before this was recorded.
        if session.client != nil || session.ending == .expired { hasSignedIn = true }
        else if session.ending == .forgotten { hasSignedIn = false }
        if let client = session.client { store.use(client, demo: false) }
        else if hasSignedIn || session.ending == .expired || session.canRetryRestore { store.requireSignIn() }
        else { useDemo() }
    }
    private func isMissingSource(_ cardID: String) -> Bool { configuration.ownedLayout.ownership.missingSourceCards[cardID] != nil }
    private var hasHostCards: Bool {
        configuration.configuration.cards.contains { !isMissingSource($0.id) && ["hosts", "hostChart"].contains($0.type) && $0.binding.source == "beszel" && policy.resolve(card: $0, source: nil) == nil }
    }
    private var liveSources: [OperationalSource] { data.liveSources }
    private var runtimeRules: DashboardPresentationRules {
        let compactGrid = configuration.configuration.cards.allSatisfy { $0.presentationDensity == .compact }
        return .init(density: compactGrid ? .compact : .standard, visualDensity: configuration.configuration.resolvedVisualDensity)
    }
    private var runtimeSpacing: CGFloat { runtimeRules.gridSpacing }
    #if !os(tvOS)
    /// Desktop and touch minimums; the rules' defaults are 10-foot tvOS widths.
    private var runtimeMinimumCardWidth: Double {
        switch configuration.configuration.resolvedVisualDensity {
        case .compact: 280
        case .standard: 320
        case .comfortable: 380
        }
    }
    #endif
    private var runtimeColumnCount: Int {
        #if os(tvOS)
        runtimeRules.columnCount(availableWidth: contentWidth - DashboardStyle.pagePadding * 2, requestedColumns: configuration.configuration.columns, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
        #else
        runtimeRules.columnCount(availableWidth: contentWidth - DashboardStyle.pagePadding * 2, requestedColumns: configuration.configuration.columns, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, minimumCardWidth: runtimeMinimumCardWidth)
        #endif
    }
    private var runtimeColumns: [GridItem] {
        #if os(tvOS)
        Array(repeating: GridItem(.flexible(), spacing: runtimeSpacing), count: runtimeColumnCount)
        #else
        Array(repeating: GridItem(.flexible(), spacing: runtimeSpacing, alignment: .top), count: runtimeColumnCount)
        #endif
    }
    #if !os(tvOS)
    /// Two-column reflow for card sections: the compact single column becomes two
    /// independent columns when width allows, keeping the fold as the gutter.
    @ViewBuilder private func reflowCards(_ cards: [DashboardConfiguration.Card], now: Date) -> some View {
        let columns = runtimeColumnCount
        if dynamicTypeSize.isAccessibilitySize || columns <= 1 {
            LazyVStack(spacing: DashboardStyle.spacing) {
                ForEach(cards) { card in configuredCard(card, now: now) }
            }
        } else if columns == 2 {
            DashboardReflowLayout(spacing: runtimeSpacing, minimumCardWidth: CGFloat(runtimeMinimumCardWidth), fold: foldMetrics, direction: layoutDirection) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { pair in
                    configuredCard(pair.element, now: now)
                        .dashboardReflowColumn(pair.offset % 2 == 0 ? 0 : 1)
                }
            }
        } else {
            LazyVGrid(columns: runtimeColumns, spacing: DashboardStyle.spacing) {
                ForEach(cards) { card in configuredCard(card, now: now) }
            }
        }
    }
    #endif
    #if os(tvOS)
    private struct TelevisionCell: Identifiable {
        struct ID: Hashable {
            let cardID: String
            let hostID: String?
        }
        let id: ID
        let card: DashboardConfiguration.Card
    }
    private func televisionCells(for cards: [DashboardConfiguration.Card]) -> [TelevisionCell] {
        cards.flatMap { card -> [TelevisionCell] in
            guard !isMissingSource(card.id), policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) == nil, card.type == "hosts", card.binding.source == "beszel" else {
                return [TelevisionCell(id: .init(cardID: card.id, hostID: nil), card: card)]
            }
            let hosts = store.hosts.filter { card.binding.hostId == nil || card.binding.hostId == $0.id }
            if hosts.isEmpty {
                if (store.loading || restoringSession), card.binding.hostId == nil {
                    return (0..<runtimeColumns.count).map { index in
                        TelevisionCell(id: .init(cardID: card.id, hostID: "pending-\(index)"), card: card)
                    }
                }
                return card.binding.hostId == nil ? [] : [TelevisionCell(id: .init(cardID: card.id, hostID: card.binding.hostId), card: card)]
            }
            return hosts.map { host in
                var singleHost = card
                singleHost.binding.hostId = host.id
                return TelevisionCell(id: .init(cardID: card.id, hostID: host.id), card: singleHost)
            }
        }
    }
    private struct ScreenPage {
        let title: String?
        let cells: [TelevisionCell]
    }
    private var pageColumns: Int {
        DashboardPresentationRules(density: .compact, visualDensity: configuration.configuration.resolvedVisualDensity)
            .columnCount(availableWidth: contentWidth - DashboardStyle.pagePadding * 2,
                         requestedColumns: configuration.configuration.columns)
    }
    private var screenPages: [ScreenPage] {
        var result: [ScreenPage] = []
        for section in configuration.configuration.orderedSections {
            let cards = section.cardIDs.compactMap { id in configuration.configuration.cards.first { $0.id == id } }
            var current: [TelevisionCell] = []
            let title = configuration.configuration.sections == nil ? nil : section.title
            for cell in televisionCells(for: cards) {
                let candidate = current + [cell]
                let placements = WidgetGridPlacement.place(sizes: candidate.map { $0.card.size ?? .small }, columns: pageColumns)
                if !current.isEmpty && placements.contains(where: { $0.row + $0.span.rows > 2 }) {
                    result.append(ScreenPage(title: title, cells: current)); current = []
                }
                current.append(cell)
            }
            if !current.isEmpty { result.append(ScreenPage(title: title, cells: current)) }
        }
        return result
    }
    private func moveScreenPage(_ direction: MoveCommandDirection) -> Bool {
        guard configuration.configuration.usesScreenPaging, !dynamicTypeSize.isAccessibilitySize,
              screenPages.count > 1, direction == .left || direction == .right else { return false }
        let step = direction == .right ? 1 : -1
        screenPage = (min(screenPage, screenPages.count - 1) + step + screenPages.count) % screenPages.count
        return true
    }
    @ViewBuilder private func televisionPages(now: Date) -> some View {
        let pages = screenPages
        if !pages.isEmpty {
            let index = min(screenPage, pages.count - 1)
            let page = pages[index]
            let spacing = CGFloat(DashboardPresentationRules(density: .compact, visualDensity: configuration.configuration.resolvedVisualDensity).gridSpacing)
            VStack(alignment: .leading, spacing: 16) {
                if let title = page.title { Text(title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader) }
                GeometryReader { available in
                let unit = max(1, (available.size.width - CGFloat(pageColumns - 1) * spacing) / CGFloat(pageColumns))
                let rowHeight = max(1, (available.size.height - spacing) / 2)
                DashboardSizedGrid(columns: pageColumns, unit: unit, spacing: spacing,
                                   sizes: page.cells.map { $0.card.size ?? .small }, direction: layoutDirection, rowUnit: rowHeight) {
                    ForEach(page.cells) { cell in
                        let span = (cell.card.size ?? WidgetSize.small).span(inColumns: pageColumns)
                        var card: DashboardConfiguration.Card { var c = cell.card; c.size = c.size ?? .small; return c }
                        configuredCard(card, now: now)
                            .frame(width: CGFloat(span.columns) * (unit + spacing) - spacing,
                                   height: CGFloat(span.rows) * (rowHeight + spacing) - spacing)
                    }
                }
                }
                if pages.count > 1 {
                    HStack {
                        Button("Previous page", systemImage: "chevron.left") { screenPage = (index + pages.count - 1) % pages.count }
                        Text("\(index + 1) / \(pages.count)").monospacedDigit().accessibilityIdentifier("dashboard-page-indicator")
                        Button("Next page", systemImage: "chevron.right") { screenPage = (index + 1) % pages.count }
                    }.font(.caption).buttonStyle(.borderless)
                }
            }
            .frame(height: max(400, contentHeight - DashboardStyle.pagePadding * 2), alignment: .topLeading)
            .accessibilityIdentifier("dashboard-screen-page")
        }
    }
    @ViewBuilder private func televisionGrid(cards: [DashboardConfiguration.Card], now: Date, requestedColumns: Int? = nil) -> some View {
        let cells = televisionCells(for: cards)
        // Eager cells retain offscreen focus candidates. A flat identity scope
        // also preserves a card's navigation state when it moves between rows.
        VStack(alignment: .leading, spacing: DashboardStyle.spacing) {
            ForEach(televisionRuns(cells)) { run in
                let density: DashboardConfiguration.Density = run.sized || run.cells.allSatisfy { $0.card.presentationDensity == .compact } ? .compact : run.cells.allSatisfy { $0.card.presentationDensity == .detailed } ? .detailed : .standard
                let rules = DashboardPresentationRules(density: density, visualDensity: configuration.configuration.resolvedVisualDensity)
                let columns = rules.columnCount(availableWidth: contentWidth - DashboardStyle.pagePadding * 2, requestedColumns: requestedColumns ?? configuration.configuration.columns, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize)
                let spacing = CGFloat(rules.gridSpacing)
                let availableUnit = max(1, (contentWidth - DashboardStyle.pagePadding * 2 - spacing * CGFloat(columns - 1)) / CGFloat(columns))
                let width = run.sized ? min(availableUnit, max(160, (contentHeight - DashboardStyle.pagePadding * 2 - 100 - spacing) / 2)) : availableUnit
                if run.sized && !dynamicTypeSize.isAccessibilitySize {
                    DashboardSizedGrid(columns: columns, unit: width, spacing: spacing,
                                       sizes: run.cells.map { $0.card.size ?? .small }, direction: layoutDirection) {
                        ForEach(run.cells) { cell in
                            let span = (cell.card.size ?? WidgetSize.small).span(inColumns: columns)
                            configuredCard(cell.card, now: now)
                                .frame(width: CGFloat(span.columns) * (width + spacing) - spacing,
                                       height: CGFloat(span.rows) * (width + spacing) - spacing)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    TelevisionCardLayout(columns: columns, cellWidth: width, spacing: spacing, direction: layoutDirection) {
                        ForEach(run.cells) { cell in
                            configuredCard(cell.card, now: now).frame(width: width, alignment: .topLeading)
                        }
                    }
                }
            }
        }
    }
    private struct TelevisionRun: Identifiable {
        var cells: [TelevisionCell]
        var sized: Bool
        var id: TelevisionCell.ID { cells[0].id }
    }
    private func televisionRuns(_ cells: [TelevisionCell]) -> [TelevisionRun] {
        var runs: [TelevisionRun] = []
        for cell in cells {
            let sized = cell.card.size != nil
            if runs.last?.sized == sized { runs[runs.count - 1].cells.append(cell) }
            else { runs.append(.init(cells: [cell], sized: sized)) }
        }
        return runs
    }
    #endif
    @ViewBuilder private func configuredCard(_ card: DashboardConfiguration.Card, now: Date) -> some View {
        if isMissingSource(card.id) {
            ImportedLayoutPresentation(card: card)
        } else if let reason = policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) {
            WidgetCard(snapshot: .init(config: .init(id: card.id, title: card.title ?? card.type, family: .unsupported, source: "Feature availability"), value: .unsupported(reason), sampledAt: nil), now: now)
        } else if card.type == "hostChart" {
            if card.binding.source == "beszel", let host = store.hosts.first(where: { $0.id == card.binding.hostId }), let selection = card.chart {
                DashboardCardLink {
                    HostDetailView(store: store, hostID: host.id, visibleMetricIDs: nil, configurationNotice: card.notice)
                } label: {
                    DashboardHostChart(title: card.title ?? HostHistoryChartCatalog.series(history: host.history, locale: locale).first(where: { $0.id == selection.seriesID })?.title ?? selection.seriesID, hostName: host.name,
                        resolution: HostHistoryChartProjection.resolve(selection: selection, history: host.history, locale: locale),
                        style: selection.style, size: card.size, density: card.presentationDensity,
                        isDemo: store.isDemo, stale: host.isStale(at: now) || store.error != nil, now: now)
                }.dashboardCardStyle().accessibilityIdentifier("chart-\(card.id)")
            } else {
                Text("Selected chart source or host is unavailable. Your saved selection is unchanged.")
                    .padding().accessibilityIdentifier("chart-unavailable-\(card.id)")
            }
        } else if card.type == "hosts", card.binding.source == "beszel" {
            let hosts = store.hosts.filter { card.binding.hostId == nil || $0.id == card.binding.hostId }
            ForEach(hosts) { host in
                DashboardCardLink { HostDetailView(store: store, hostID: host.id, visibleMetricIDs: card.binding.fieldKeys, configurationNotice: card.notice) } label: {
                    VStack(alignment: .leading) {
                        if let size = card.size, !dynamicTypeSize.isAccessibilitySize {
                            DashboardHostSummary(host: host, size: size, density: card.presentationDensity, stale: host.isStale(at: now) || store.error != nil, isDemo: store.isDemo, title: card.title, notice: dashboardViewPolicy.showsConfigurationNotices ? card.notice : nil)
                        } else {
                        if let title = card.title { Text(title).font(.headline) }
                        if dashboardViewPolicy.showsConfigurationNotices, let notice = card.notice { Text(notice).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                        if card.presentationDensity == .compact {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .center, spacing: 10) {
                                    Text(host.name).font(.headline).lineLimit(1)
                                    Spacer(minLength: 8)
                                    if store.isDemo {
                                        StatusBadgePill(text: String(localized: "DEMO DATA", locale: locale), tint: .secondary)
                                    }
                                    StatusBadgePill(
                                        text: host.state.title(locale: locale),
                                        systemImage: host.state.systemImage,
                                        tint: host.state == .up && !(host.isStale(at: now) || store.error != nil) ? .green : .orange
                                    )
                                }
                                Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale)) • RAM \(MetricFormatting.percent(host.memory, locale: locale))")
                                    .font(.title3.bold()).fontDesign(.rounded).monospacedDigit()
                                Text("\(host.state.title(locale: locale)) • \(host.isStale(at: now) || store.error != nil ? String(localized: "Stale", locale: locale) : host.state == .up ? String(localized: "Current", locale: locale) : String(localized: "Last known sample", locale: locale))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(DashboardStyle.cardPadding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .dashboardCardSurface()
                        } else {
                            HostCard(host: host, now: now, interrupted: store.error != nil, detailed: card.presentationDensity == .detailed, isDemo: store.isDemo)
                        }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.dashboardCardStyle().accessibilityIdentifier("host-\(host.id)")
                    .accessibilityHint("Opens CPU and memory history")
            }
            if hosts.isEmpty {
                if store.loading || restoringSession {
                    LoadingDashboardCard(title: "Loading computer", compact: card.presentationDensity == .compact,
                        widgetSize: dynamicTypeSize.isAccessibilitySize ? nil : card.size, density: card.presentationDensity)
                } else if card.binding.hostId != nil { Text("Configured host is not visible").foregroundStyle(.orange) }
            }
        } else {
            if deployment.configuration.source(id: card.binding.source) != nil && operational.snapshots[card.binding.source] == nil {
                LoadingDashboardCard(title: card.title ?? "Loading source", compact: card.presentationDensity == .compact,
                        widgetSize: dynamicTypeSize.isAccessibilitySize ? nil : card.size, density: card.presentationDensity)
                    .accessibilityIdentifier("widget-\(card.id)")
            } else {
                WidgetCard(snapshot: configuredSnapshot(card), now: now, compact: card.presentationDensity == .compact, configurationNotice: card.notice, showsConfigurationNotice: dashboardViewPolicy.showsConfigurationNotices, widgetSize: dynamicTypeSize.isAccessibilitySize ? nil : card.size, density: card.presentationDensity)
            }
        }
    }
    private func configuredSnapshot(_ card: DashboardConfiguration.Card) -> WidgetSnapshot {
        #if DEBUG
        if let snapshot = ScreenshotScene.current?.snapshot(sourceID: card.binding.source, now: fixtureTime) { return snapshot }
        #endif
        return DashboardCardSnapshotResolver.resolveSnapshot(
            card: card,
            configuredSource: deployment.configuration.source(id: card.binding.source),
            operationalSnapshots: operational.snapshots,
            policy: policy,
            fixtureTime: fixtureTime,
            locale: locale
        )
    }
    private var demoSelection: ((DemoScenario) -> Void)? {
        guard store.isDemo, session.client == nil else { return nil }
        return { scene in selectDemoScenario(scene) }
    }

    private func selectDemoScenario(_ next: DemoScenario) {
        guard store.isDemo, session.client == nil, !restoringSession, !session.working else { return }
        scenario = next
        useDemo()
        showSettings = false
        Task { await refreshHosts() }
    }

    private func useDemo() {
        #if DEBUG
        // Screenshot captures show the invented homelab as an ordinary connected hub.
        if let scene = ScreenshotScene.current { return store.use(scene.provider, demo: false) }
        #endif
        store.use(FixtureProvider(scenario: scenario, now: Date()), demo: true)
    }
}
#if os(iOS)
/// Computers navigate rows into host history. NavigationSplitView keeps the list
/// beside the detail on iPhone Duo/iPad regular width and collapses to a stack on compact iPhone.
private struct MobileComputersSplitView: View {
    let store: DashboardStore
    let refresh: () async -> Void
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedHostID: String?
    @State private var searchText = ""
    @State private var needsAttentionOnly = false

    private var visibleHosts: [HostSnapshot] {
        store.hosts.filtered(searchQuery: searchText, needsAttentionOnly: needsAttentionOnly, locale: locale)
    }

    var body: some View {
        NavigationSplitView {
            Group {
                if store.hosts.isEmpty {
                    ContentUnavailableView(
                        "No hosts visible",
                        systemImage: "desktopcomputer",
                        description: Text(store.isDemo ? String(localized: "This demo scene contains no computers. Choose Healthy to restore sample metrics.", locale: locale) : String(localized: "Check that this Beszel account has access to your hosts.", locale: locale))
                    )
                } else {
                    List(selection: $selectedHostID) {
                        ForEach(visibleHosts) { host in
                            HStack(spacing: 12) {
                                DashboardIconBadge(
                                    systemImage: host.name.contains("Mini") ? "macmini" : "desktopcomputer",
                                    tint: host.state == .up && store.error == nil ? .accentColor : .orange
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(host.name).font(.headline)
                                    Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale)) • RAM \(MetricFormatting.percent(host.memory, locale: locale)) • Disk \(MetricFormatting.percent(host.disk, locale: locale))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 8)
                                StatusBadgePill(
                                    text: host.state.title(locale: locale), systemImage: host.state.systemImage,
                                    tint: host.state == .up && store.error == nil ? .green : .orange
                                )
                            }
                            .padding(.vertical, 2)
                            .accessibilityIdentifier("computer-\(host.id)")
                            .tag(host.id)
                        }
                    }
                    .refreshable { await refresh() }
                    // An overlay keeps the list, its search field and pull to refresh in place when nothing matches.
                    .overlay {
                        if visibleHosts.isEmpty { noMatches }
                    }
                    .searchable(text: $searchText, prompt: Text("Search computers"))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) { filterMenu }
                    }
                }
            }
            .navigationTitle("Computers")
            .navigationBarTitleDisplayMode(.large)
            .navigationSplitViewColumnWidth(min: 240, ideal: 300)
        } detail: {
            NavigationStack {
                if let selectedHostID, let host = store.hosts.first(where: { $0.id == selectedHostID }) {
                    HostDetailView(store: store, hostID: host.id)
                } else {
                    ContentUnavailableView("Select a Computer", systemImage: "desktopcomputer", description: Text("Choose a computer to view its history and metric details."))
                }
            }
        }
        .onAppear { selectFirstHostIfNeeded() }
        // Watches which computers exist, not their states: a computer that recovers while its
        // history is open leaves the filtered list without closing that history.
        .onChange(of: store.hosts.map(\.id)) { _, _ in selectFirstHostIfNeeded() }
        .onChange(of: searchText) { _, _ in selectFirstHostIfNeeded() }
        .onChange(of: needsAttentionOnly) { _, _ in selectFirstHostIfNeeded() }
        .onChange(of: horizontalSizeClass) { _, sizeClass in
            // A regular-only selection must not strand compact iPhone on the detail column;
            // refill it when expanding so regular width never opens to an empty detail.
            if sizeClass == .compact {
                selectedHostID = nil
            } else {
                selectFirstHostIfNeeded()
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Filter computers", selection: $needsAttentionOnly) {
                Label("All computers", systemImage: "desktopcomputer").tag(false)
                Label("Needs attention", systemImage: "exclamationmark.triangle").tag(true)
            }
            .pickerStyle(.inline)
        } label: {
            Label("Filter computers", systemImage: needsAttentionOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityValue(needsAttentionOnly ? Text("Needs attention") : Text("All computers"))
        .accessibilityIdentifier("computers-filter")
    }

    @ViewBuilder private var noMatches: some View {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // "Last reported" stays true while the hub is unreachable.
            ContentUnavailableView("No matching computers", systemImage: "desktopcomputer", description: Text("Every computer last reported Up."))
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func selectFirstHostIfNeeded() {
        let visible = visibleHosts
        if let current = selectedHostID, visible.contains(where: { $0.id == current }) { return }
        // Compact width must never keep a vanished host selected: that strands the detail column on a placeholder.
        selectedHostID = horizontalSizeClass == .compact ? nil : visible.first?.id
    }
}
#endif
private struct LoadingDashboardCard: View {
    @Environment(\.dashboardVisualDensity) private var visualDensity
    let title: String
    let compact: Bool
    var widgetSize: WidgetSize?
    var density: DashboardConfiguration.Density = .standard
    private var fillsSizedCell: Bool { widgetSize != nil }
    private var rules: DashboardPresentationRules { .init(density: density, visualDensity: visualDensity) }
    private var sizedTitleFont: Font { widgetSize == .small ? .headline : visualDensity.titleFont }
    var body: some View {
        VStack(alignment: .leading, spacing: widgetSize.map { CGFloat(rules.boundedContentSpacing(for: $0)) } ?? 24) {
            Text(title)
                .font(fillsSizedCell ? sizedTitleFont : .title2.bold())
                .lineLimit(widgetSize.map { rules.boundedTitleLineLimit(for: $0) })
                .accessibilityAddTraits(.isHeader)
            ForEach(0..<(compact ? 2 : 3), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(height: 28)
            }
            Text("Waiting for first sample").font(.caption).foregroundStyle(.secondary)
        }
        .padding(widgetSize.map { CGFloat(rules.boundedCardPadding(for: $0)) } ?? DashboardStyle.cardPadding)
        .frame(maxWidth: .infinity, minHeight: fillsSizedCell ? nil : (compact ? 180 : 320),
               maxHeight: fillsSizedCell ? .infinity : nil, alignment: .topLeading)
        .dashboardCardSurface()
        .accessibilityElement(children: .combine)
    }
}

struct HostCard: View {
    @Environment(\.dashboardVisualDensity) private var visualDensity
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let host: HostSnapshot
    let now: Date
    let interrupted: Bool
    var detailed = false
    var isDemo = false
    var stale: Bool { interrupted || host.isStale(at: now) }
    private var isHealthy: Bool { host.state == .up && !stale }
    private var cpuHistoryPoints: [MetricSeriesPoint] {
        MetricSeries.oneMinutePoints(from: host.history, value: { $0.cpu })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: DashboardStyle.cardSpacing) {
            HStack(alignment: .center, spacing: 10) {
                DashboardIconBadge(
                    systemImage: host.name.contains("Mini") ? "macmini" : "desktopcomputer",
                    tint: isHealthy ? .accentColor : .orange
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.name)
                        .font(visualDensity.titleFont.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if isDemo {
                        Text("DEMO DATA")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                StatusBadgePill(
                    text: host.state.title(locale: locale),
                    systemImage: host.state.systemImage,
                    tint: isHealthy ? .green : .orange
                )
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DashboardStyle.metricSpacing) { metrics }
                VStack(alignment: .leading, spacing: 12) { metrics }
            }
            if cpuHistoryPoints.count >= 2 && !dynamicTypeSize.isAccessibilitySize {
                Chart(cpuHistoryPoints) { point in
                    AreaMark(
                        x: .value("Time", point.date),
                        y: .value("CPU", point.value),
                        series: .value("Segment", point.segment)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                DashboardDesign.utilizationColor(for: host.cpu).opacity(0.20),
                                DashboardDesign.utilizationColor(for: host.cpu).opacity(0.01)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("CPU", point.value),
                        series: .value("Segment", point.segment)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(DashboardDesign.utilizationColor(for: host.cpu))
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: DashboardStyle.sparklineHeight)
                .accessibilityHidden(true)
            }
            Divider()
            adaptiveLayout {
                Label(MetricFormatting.network(host.bytesPerSecond, locale: locale), systemImage: "arrow.up.arrow.down")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Text(stale ? String(localized: "STALE • Last known", locale: locale) : host.state == .up ? String(localized: "Current sample", locale: locale) : String(localized: "Last known sample", locale: locale))
                        .foregroundStyle(stale ? .orange : .secondary)
                    if let date = host.sampledAt {
                        Text("• \(MetricFormatting.timestamp(date, locale: locale))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("• Sample time unavailable")
                            .foregroundStyle(.orange)
                    }
                }
            }.font(.caption)
            if detailed {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Memory: \(MetricFormatting.value(host.metrics?.memoryUsedBytes, unit: .gibibytes, locale: locale)) • Disk: \(MetricFormatting.value(host.metrics?.diskUsedBytes, unit: .gibibytes, locale: locale))")
                    Text("Uptime: \(MetricFormatting.uptime(host.uptimeSeconds, locale: locale))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
        #if os(tvOS)
        // Standard base suits 10-foot viewing; the density setting still applies (20/24/28).
        .padding(DashboardPresentationRules(density: .standard, visualDensity: visualDensity).cardPadding)
        #else
        // Compact base keeps the tighter native card while the density setting still applies (12/16/20).
        .padding(DashboardPresentationRules(density: .compact, visualDensity: visualDensity).cardPadding)
        #endif
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashboardCardSurface()
        .accessibilityElement(children: .combine)
    }
    private var adaptiveLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    }
    @ViewBuilder private var metrics: some View {
        metric("CPU", percent: host.cpu, value: MetricFormatting.percent(host.cpu, locale: locale))
        metric("RAM", percent: host.memory, value: MetricFormatting.percent(host.memory, locale: locale))
        metric("DISK", percent: host.disk, value: MetricFormatting.percent(host.disk, locale: locale))
    }
    private func metric(_ label: LocalizedStringKey, percent: Double?, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            // Reserve the widest value so live samples never reflow the row.
            Text(MetricFormatting.percent(100, locale: locale))
                .font(visualDensity.valueFont.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: true)
                .hidden().accessibilityHidden(true)
                .overlay(alignment: .leading) {
                    Text(value)
                        .font(visualDensity.valueFont.weight(.semibold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: true)
                }
            MetricUtilizationBar(percent: percent)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct HostDetailView: View {
    let store: DashboardStore
    let hostID: String
    var visibleMetricIDs: [String]? = nil
    var configurationNotice: String? = nil
    var body: some View {
        if let host = store.hosts.first(where: { $0.id == hostID }) {
            HostHistoryView(host: host, visibleMetricIDs: visibleMetricIDs, isDemo: store.isDemo, error: store.error, configurationNotice: configurationNotice)
        } else { ContentUnavailableView("Host no longer visible", systemImage: "desktopcomputer") }
    }
}

struct HostHistoryView: View {
    @Environment(\.locale) private var locale
    let host: HostSnapshot
    var visibleMetricIDs: [String]? = nil
    var isDemo = false
    var error: String? = nil
    var presentationDate: Date? = nil
    var configurationNotice: String? = nil
    var body: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(isDemo ? String(localized: "DEMO HISTORY", locale: locale) : String(localized: "BESZEL HISTORY", locale: locale))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    TimelineView(.periodic(from: .now, by: 10)) { context in
                        HostCard(host: host, now: presentationDate ?? context.date, interrupted: error != nil, isDemo: isDemo)
                    }
                    if let error { Text(error).foregroundStyle(.orange) }
                    if let configurationNotice { Text(configurationNotice).font(.caption).foregroundStyle(.secondary) }
                    if host.historyUnavailable { HistoryUnavailableNotice(hasSamples: !host.history.isEmpty) }
                    NavigationLink {
                        HostMetricsDetail(host: host, visibleMetricIDs: visibleMetricIDs, isDemo: isDemo, interrupted: error != nil, presentationDate: presentationDate)
                    } label: {
                        HStack(spacing: 12) {
                            DashboardIconBadge(systemImage: "gauge.with.dots.needle.67percent", tint: .accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Detailed metrics").font(.headline)
                                Text("Per-core CPU, memory, disks, sensors, and history")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        .padding(DashboardStyle.cardPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .dashboardCardSurface()
                    }
                    .dashboardCardStyle()
                    .accessibilityLabel("Detailed metrics")
                    .accessibilityIdentifier("detailed-metrics")
                    VStack(alignment: .leading, spacing: 14) {
                        Text("CPU & memory • Latest \(host.history.count) samples")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        if host.history.isEmpty {
                            ContentUnavailableView("No history available", systemImage: "chart.xyaxis.line", description: Text("No history available for this host."))
                        } else {
                            Chart {
                                ForEach(MetricSeries.oneMinutePoints(from: host.history, value: { $0.cpu })) { point in
                                    AreaMark(x: .value("Time", point.date), y: .value("Percent", point.value), series: .value("Segment", "CPU-\(point.segment)"), stacking: .unstacked)
                                        .interpolationMethod(.catmullRom)
                                        .foregroundStyle(by: .value("Metric", "CPU"))
                                        .opacity(0.14)
                                    LineMark(x: .value("Time", point.date), y: .value("Percent", point.value), series: .value("Segment", "CPU-\(point.segment)"))
                                        .interpolationMethod(.catmullRom)
                                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                        .foregroundStyle(by: .value("Metric", "CPU"))
                                }
                                ForEach(MetricSeries.oneMinutePoints(from: host.history, value: { $0.memory })) { point in
                                    AreaMark(x: .value("Time", point.date), y: .value("Percent", point.value), series: .value("Segment", "RAM-\(point.segment)"), stacking: .unstacked)
                                        .interpolationMethod(.catmullRom)
                                        .foregroundStyle(by: .value("Metric", "RAM"))
                                        .opacity(0.14)
                                    LineMark(x: .value("Time", point.date), y: .value("Percent", point.value), series: .value("Segment", "RAM-\(point.segment)"))
                                        .interpolationMethod(.catmullRom)
                                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                        .foregroundStyle(by: .value("Metric", "RAM"))
                                }
                            }
                            .chartForegroundStyleScale(["CPU": Color.blue, "RAM": Color.purple])
                            .chartYScale(domain: 0...100)
                            .chartYAxisLabel("Usage %")
                            .frame(height: 280)
                            .accessibilityLabel("CPU and memory history, \(host.history.count) samples")
                        }
                    }
                    .padding(DashboardStyle.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dashboardCardSurface()
                }.padding(DashboardStyle.pagePadding)
        }
        #if !os(tvOS)
        .background(DashboardCanvasBackdrop(appearance: DashboardAppearance()))
        .navigationTitle(host.name)
        #else
        .editorTitle(String(localized: "History", locale: locale))
        #endif
    }
}
struct ConnectionView: View {
    @Environment(\.locale) private var locale
    let session: BeszelSessionCoordinator
    let connected: (ServerAddress) -> Void
    let retryRestore: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
    private enum Field: Hashable {
        case server, email, password
    }
    @FocusState private var focusedField: Field?
    @State private var serverText: String
    @State private var email = ""
    @State private var password = ""
    @State private var remember = true
    @State private var working = false
    @State private var error: String?
    @State private var loginTask: Task<Void, Never>?
    init(server: ServerAddress?, session: BeszelSessionCoordinator, connected: @escaping (ServerAddress) -> Void, retryRestore: (() -> Void)? = nil) {
        self.session = session
        self.retryRestore = retryRestore
        self.connected = connected
        _serverText = State(initialValue: server?.url.absoluteString ?? "")
    }
    var body: some View {
        Form {
            // A restore failure leads; sign-in failures stay beside the account fields and actions.
            if offersRestoreRetry, let retryRestore {
                Section {
                    if let sessionError = session.error {
                        Label(sessionError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("sign-in-error")
                    }
                    Button("Retry saved sign-in", action: retryRestore)
                        .accessibilityIdentifier("session-retry")
                }
            }
            #if os(tvOS)
            Section {
                Text("Use your existing Beszel account. Private servers require access to their network.")
            }
            #endif
            Section {
                TextField("Beszel server URL", text: $serverText, prompt: serverPrompt)
                    .focused($focusedField, equals: .server)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .email }
                    .autocorrectionDisabled().disabled(working)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never).keyboardType(.URL)
                    #endif
                    .accessibilityIdentifier("beszel-server")
            } header: {
                Text("Server")
            } footer: {
                serverTransportNote
            }
            Section("Account") {
                TextField("Email", text: $email)
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
                    .textContentType(.username)
                    #if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                    .autocorrectionDisabled().disabled(working)
                    .accessibilityLabel("Beszel account email")
                SecureField("Password", text: $password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { submitConnection() }
                    .textContentType(.password)
                    .disabled(working)
            }
            Section {
                Toggle("Remember on this device", isOn: $remember)
                    .disabled(working)
                    .accessibilityIdentifier("remember-beszel-session")
            } footer: {
                Text("Remember stores only a server-scoped session token in this device’s Keychain. Your password is never saved. Turn this off to sign in for this app session only.")
            }
            if !offersRestoreRetry, let sessionError = session.error {
                Section {
                    Label(sessionError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("sign-in-error")
                }
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            if working {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Connecting…")
                    }
                }
            }
            #if os(tvOS)
            Section {
                connectButton
                cancelButton
            }
            #endif
        }
        .editorTitle(String(localized: "Connect to Beszel", locale: locale))
        #if os(tvOS)
        .frame(maxWidth: 1200)
        .frame(maxWidth: .infinity)
        #else
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                cancelButton
            }
            ToolbarItem(placement: .confirmationAction) {
                connectButton
            }
        }
        #endif
        #if AUTH_ACCEPTANCE
        .task {
            // Paired-device test intake only; never compiled into a distribution build.
            do {
            if let supplied = try AuthAcceptanceIntake.consume() {
                serverText = supplied.origin
                email = supplied.email
                password = supplied.password
            } else { error = "Acceptance handoff missing" }
            } catch { self.error = "Acceptance handoff error \((error as NSError).code)" }
        }
        #endif
        .onDisappear { loginTask?.cancel(); if working { session.cancelPending() }; password = "" }
    }
    private var offersRestoreRetry: Bool { retryRestore != nil && session.canRetryRestore }
    private var serverPrompt: Text? {
        #if os(tvOS)
        nil // A TV field has no separate label, so its title is the placeholder.
        #else
        Text("https://beszel.example.com")
        #endif
    }
    private var serverTransportNote: some View {
        Text((try? ServerAddress(serverText))?.url.scheme == "http" ? String(localized: "HTTP sends your password and session token without TLS. Use a network you trust; HTTPS is recommended.", locale: locale) : String(localized: "Credentials go only to the server shown above. HTTPS is recommended. Other sources connect separately.", locale: locale))
            .font(.callout)
            .foregroundStyle(.secondary)
    }
    private var canSubmitConnection: Bool { !working && !email.isEmpty && !password.isEmpty }
    private func submitConnection() {
        guard canSubmitConnection else { return }
        working = true
        error = nil
        loginTask = Task {
            defer { password = ""; working = false }
            do {
                let address: ServerAddress
                address = try ServerAddress(serverText)
                let previousRevision = session.revision
                await session.signIn(server: address, email: email, password: password, remember: remember)
                guard !Task.isCancelled else { return }
                if session.revision != previousRevision, session.client != nil {
                    connected(address)
                    closeView()
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? DashboardError)?.localizedDescription ?? String(localized: "Unable to connect.", locale: locale)
            }
        }
    }
    private var connectButton: some View {
        Button {
            submitConnection()
        } label: {
            EditorBarLabel("Connect", systemImage: "checkmark")
        }
        .disabled(!canSubmitConnection)
        .accessibilityIdentifier("sign-in-submit")
    }
    private var cancelButton: some View {
        Button(role: .cancel) { loginTask?.cancel(); session.cancelPending(); password = ""; closeView() } label: {
            EditorBarLabel("Cancel", systemImage: "xmark")
        }
            .accessibilityIdentifier("sign-in-cancel")
            #if os(macOS)
            .keyboardShortcut(.cancelAction)
            #endif
    }
    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
    }
}
struct AboutPrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
    }
    var body: some View {
        #if os(tvOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
                    .font(.caption).foregroundStyle(.secondary)
                section("Understand your data", "Computers show sample data until you connect or a saved Beszel sign-in is restored. Connect signs in to the server you enter. Homepage cards connect separately and show their own source, freshness, and authorization state.")
                section("Credentials and connections", "Beszel Remember saves only a server-scoped Beszel session token. Source credentials are separate: enabling Remember there saves the source username/password or token in this device’s non-syncing Keychain. Disconnect and forget removes the saved sign-in and returns computers to demo data. It does not stop Homepage requests. To stop summary requests, open Settings → Homepage sources → Advanced: source JSON → Remove sources.")
                section("Saved on this device", "Your last valid dashboard and source configurations, and the selected Beszel server address, are saved locally. Reset replaces only the dashboard layout. The configuration download URL is not saved. Do not paste passwords or tokens into configuration JSON.")
                section("When a source is unavailable", "Check that this device can reach your private network, then use Refresh. Each card identifies stale or unavailable data. Source authorization must be configured at that service; signing in to Beszel does not authorize Homepage integrations.")
                Button("Close") { closeView() }.accessibilityIdentifier("about-close")
            }.padding(DashboardStyle.pagePadding).frame(maxWidth: 900, alignment: .leading)
        }
        .editorTitle(String(localized: "About & privacy"))
        #else
        Group {
            #if os(macOS)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
                        .font(.caption).foregroundStyle(.secondary)
                    aboutSections
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #else
            Form {
                Section {
                    LabeledContent("Version", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
                }
                aboutSections
            }
            .formStyle(.grouped)
            #endif
        }
        .navigationTitle("About & privacy")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { closeView() } label: { EditorBarLabel("Close", systemImage: "xmark") }
                    .accessibilityIdentifier("about-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
        }
        #endif
    }
    @ViewBuilder private var aboutSections: some View {
        section("Understand your data", "Computers show sample data until you connect or a saved Beszel sign-in is restored. Connect signs in to the server you enter. Homepage cards connect separately and show their own source, freshness, and authorization state.")
        section("Credentials and connections", "Beszel Remember saves only a server-scoped Beszel session token. Source credentials are separate: enabling Remember there saves the source username/password or token in this device’s non-syncing Keychain. Disconnect and forget removes the saved sign-in and returns computers to demo data. It does not stop Homepage requests. To stop summary requests, open Settings → Homepage sources → Advanced: source JSON → Remove sources.")
        section("Saved on this device", "Your last valid dashboard and source configurations, and the selected Beszel server address, are saved locally. Reset replaces only the dashboard layout. The configuration download URL is not saved. Do not paste passwords or tokens into configuration JSON.")
        section("When a source is unavailable", "Check that this device can reach your private network, then use Refresh. Each card identifies stale or unavailable data. Source authorization must be configured at that service; signing in to Beszel does not authorize Homepage integrations.", identifier: "about-last-section")
    }
    private func section(_ title: LocalizedStringKey, _ text: LocalizedStringKey, identifier: String? = nil) -> some View {
        #if os(tvOS) || os(macOS)
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            sectionBody(text, identifier: identifier)
        }
        #if os(tvOS)
        .focusable()
        #endif
        #else
        Section(title) {
            sectionBody(text, identifier: identifier)
        }
        #endif
    }
    @ViewBuilder private func sectionBody(_ text: LocalizedStringKey, identifier: String?) -> some View {
        if let identifier {
            Text(text).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
        } else {
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

func percent(_ value: Double?) -> String { MetricFormatting.percent(value) }
func network(_ value: Double?) -> String { MetricFormatting.network(value) }
@MainActor private func dashboardPreview() -> DashboardView {
    let defaults = UserDefaults(suiteName: "local.miradita.isolated-preview")!
    return DashboardView(sourceConnections: SourceConnectionCoordinator(store: MemorySourceCredentialStore()),
                         deployment: DeploymentStore(defaults: defaults, arguments: []),
                         configuration: ConfigurationStore(defaults: defaults, arguments: []))
}
#Preview("Dashboard · Light") { dashboardPreview().preferredColorScheme(.light) }
#Preview("Dashboard · Dark") { dashboardPreview().preferredColorScheme(.dark) }
#Preview("Dashboard · Accessible text") { dashboardPreview().environment(\.dynamicTypeSize, .accessibility3) }
#Preview("Stale card") {
    HostCard(host: HostSnapshot(id: "preview", name: "Mac Mini", status: "up", sampledAt: .distantPast, cpu: 23, memory: 45, disk: 62, bytesPerSecond: nil, history: []), now: .now, interrupted: false).padding(60)
}

enum DashboardStyle {
    #if os(tvOS)
    static var headerLayout: AnyLayout { AnyLayout(HStackLayout(alignment: .top, spacing: 20)) }
    static let pagePadding: CGFloat = 64
    static let cardPadding: CGFloat = 32
    static let spacing: CGFloat = 24
    static let cardSpacing: CGFloat = 20
    static let metricSpacing: CGFloat = 24
    static let sparklineHeight: CGFloat = 52
    static let metric = Font.title.weight(.semibold)
    static let minimumCardWidth: CGFloat = 580
    #else
    static var headerLayout: AnyLayout { AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) }
    static let pagePadding: CGFloat = 20
    static let cardPadding: CGFloat = 16
    static let spacing: CGFloat = 16
    static let cardSpacing: CGFloat = 14
    static let metricSpacing: CGFloat = 14
    static let sparklineHeight: CGFloat = 40
    static let metric = Font.title.weight(.semibold)
    static let minimumCardWidth: CGFloat = 320
    #endif
}

extension View {
    @ViewBuilder func dashboardCardStyle() -> some View {
        #if os(tvOS)
        buttonStyle(.card)
        #else
        buttonStyle(.plain)
        #endif
    }
}

private extension DemoScenario {
    /// Development builds can start in another sample scene, for platforms without a scene menu.
    static var atLaunch: DemoScenario {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--demo-scene"), arguments.indices.contains(flag + 1) {
            return DemoScenario(rawValue: arguments[flag + 1]) ?? .healthy
        }
        #endif
        return .healthy
    }
    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .healthy: String(localized: "Healthy", locale: locale)
        case .down: String(localized: "Host down", locale: locale)
        case .stale: String(localized: "Stale", locale: locale)
        case .error: String(localized: "Connection error", locale: locale)
        case .empty: String(localized: "No hosts", locale: locale)
        }
    }
}

#if os(tvOS)
struct TelevisionCardLayout: Layout {
    let columns: Int
    let cellWidth: CGFloat
    let spacing: CGFloat
    let direction: LayoutDirection

    private func rowHeights(_ subviews: Subviews) -> [CGFloat] {
        var heights = Array(repeating: CGFloat.zero, count: (subviews.count + columns - 1) / columns)
        for (index, subview) in subviews.enumerated() {
            let height = subview.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
            heights[index / columns] = max(heights[index / columns], height)
        }
        return heights
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = rowHeights(subviews)
        return CGSize(width: CGFloat(columns) * cellWidth + CGFloat(columns - 1) * spacing,
                      height: heights.reduce(0, +) + CGFloat(max(0, heights.count - 1)) * spacing)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = rowHeights(subviews)
        var y = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let column = index % columns
            if column == 0 && index > 0 { y += heights[index / columns - 1] + spacing }
            let visualColumn = direction == .rightToLeft ? columns - 1 - column : column
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(visualColumn) * (cellWidth + spacing), y: y),
                          anchor: .topLeading, proposal: ProposedViewSize(width: cellWidth, height: nil))
        }
    }
}
#endif


#if os(iOS)
@available(iOS 18.0, *)
private struct SidebarAdaptableTabBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            content
                .tabViewStyle(.sidebarAdaptable)
                .defaultTabBarPlacement(.sidebar)
        } else {
            content
                .tabViewStyle(.sidebarAdaptable)
        }
        #else
        content
            .tabViewStyle(.sidebarAdaptable)
        #endif
    }
}
#endif

#if AUTH_ACCEPTANCE
private enum AuthAcceptanceIntake {
    struct Profile: Decodable { let origin: String; let email: String; let password: String }
    static func consume() throws -> Profile? {
        let file = URL.cachesDirectory.appendingPathComponent("auth-acceptance.json")
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else {
            if errno == ENOENT { return nil }
            throw NSError(domain: "AcceptanceOpen", code: 1000 + Int(errno))
        }
        defer { close(descriptor) }
        // Unlink before reading/populating. Failure must never leave a usable plaintext handoff.
        guard unlink(file.path) == 0 else { throw NSError(domain: "AcceptanceUnlink", code: 2000 + Int(errno)) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size <= 16_384 else { throw DashboardError.invalidResponse }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count <= 16_384 {
            let count = read(descriptor, &buffer, min(buffer.count, 16_385 - data.count))
            if count == 0 { break }
            guard count > 0 else { throw DashboardError.invalidResponse }
            data.append(contentsOf: buffer.prefix(count))
        }
        guard data.count <= 16_384 else { throw DashboardError.invalidResponse }
        let profile = try JSONDecoder().decode(Profile.self, from: data)
        _ = try ServerAddress(profile.origin)
        guard !profile.email.isEmpty, !profile.password.isEmpty else { throw DashboardError.invalidResponse }
        return profile
    }
}
#endif
