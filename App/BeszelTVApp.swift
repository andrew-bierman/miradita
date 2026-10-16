#if AUTH_ACCEPTANCE
import Darwin
#endif
import SwiftUI
import Charts

@main struct BeszelTVApp: App {
    #if DEBUG
    private var screenshotAppearance: ColorScheme? {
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
        WindowGroup {
            DashboardView()
                #if DEBUG
                .preferredColorScheme(screenshotAppearance)
                .transformEnvironment(\.layoutDirection) { direction in
                    if ProcessInfo.processInfo.arguments.contains("--preview-rtl") { direction = .rightToLeft }
                }
                #endif
                #if os(macOS)
                .frame(minWidth: 640, minHeight: 520)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 780)
        #endif
    }
}
struct DashboardView: View {
    private let policy: CapabilityPolicy
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.locale) private var locale
    @State private var store = DashboardStore()
    @State private var configuration: ConfigurationStore
    @State private var operational = OperationalStore()
    @State private var deployment = DeploymentStore()
    @State private var activeSourceIdentity = ""
    @State private var previewError: String?
    @State private var showConfiguration = false
    @State private var showAbout = false
    @State private var contentWidth: CGFloat = 800
    @State private var fixtureTime = Date()
    @State private var showConnection = false
    @State private var session = BeszelSessionCoordinator(store: KeychainSessionTokenStore())
    @State private var restoringSession = true
    @State private var didRestoreSession = false
    @State private var activeSessionRevision: Int?
    @AppStorage("beszel.selected-server.v1") private var savedServerOrigin = ""
    #if DEBUG
    @State private var selectedServer = ServerAddress.previewAddress(arguments: ProcessInfo.processInfo.arguments)
    #else
    @State private var selectedServer: ServerAddress?
    #endif
    @State private var scenario = DemoScenario.healthy
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    init(policy: CapabilityPolicy = .current) {
        self.policy = policy
        _configuration = State(initialValue: ConfigurationStore(policy: policy))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    DashboardStyle.headerLayout {
                        VStack(alignment: .leading, spacing: 8) {
                            #if os(tvOS)
                            Text(configuration.configuration.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                            #endif
                            Text(sourceSummary).foregroundStyle(.secondary)
                                .accessibilityIdentifier("dashboard-source-summary")
                            if !liveSources.isEmpty && store.isDemo && hasHostCards {
                                Text("Computers show sample metrics until you connect to Beszel. Homepage cards use their own source and may need authorization.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        #if os(tvOS)
                        Spacer()
                        #endif
                        #if os(tvOS)
                        HStack { connectionActions }
                        #endif
                    }
                    #if os(tvOS)
                    // Extend directional focus across the full header, including its title,
                    // so a lone left-column card can reach the right-aligned controls.
                    .focusSection()
                    #endif
                    if policy.allows(.scenarioGallery) && store.isDemo && hasHostCards {
                        ScrollView(.horizontal) {
                        HStack {
                            Text("Demo scenes").foregroundStyle(.secondary)
                            ForEach(DemoScenario.allCases) { item in
                                Button { scenario = item; useDemo() } label: {
                                    Label(item.localizedTitle(locale: locale), systemImage: scenario == item ? "checkmark.circle.fill" : "circle")
                                }
                                    .accessibilityAddTraits(scenario == item ? .isSelected : [])
                            }
                        }.font(.caption).padding(.vertical, 12)
                        }.scrollIndicators(.hidden)
                    }
                    if let error = session.error {
                        Label(error, systemImage: "exclamationmark.lock.fill").foregroundStyle(.orange)
                            .accessibilityIdentifier("session-error")
                        if session.client == nil {
                            Button("Retry saved sign-in") {
                                Task {
                                    restoringSession = true
                                    await session.restore()
                                    synchronizeSession()
                                    restoringSession = false
                                }
                            }.disabled(session.working).accessibilityIdentifier("session-retry")
                        }
                        Button("Forget saved sign-in") { Task { await session.disconnect() } }
                            .disabled(session.working).accessibilityIdentifier("session-forget")
                    }
                    if let error = configuration.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).accessibilityIdentifier("dashboard-configuration-error")
                    }
                    if let error = deployment.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange).accessibilityIdentifier("dashboard-deployment-error")
                    }
                    if let previewError { Text(previewError).foregroundStyle(.orange) }
                    if hasHostCards, let error = store.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        if !store.hosts.isEmpty { Text("Showing last known values — connection interrupted").foregroundStyle(.orange) }
                        if store.needsSignIn { Button("Sign in again") { showConnection = true } }
                    }
                    if hasHostCards && !store.loading && store.error == nil && store.hosts.isEmpty {
                        ContentUnavailableView("No hosts visible", systemImage: "desktopcomputer", description: Text(store.isDemo ? String(localized: "This demo scene contains no computers. Choose Healthy to restore sample metrics.", locale: locale) : String(localized: "Check that this Beszel account has access to your hosts.", locale: locale)))
                    }
                    TimelineView(.periodic(from: .now, by: 10)) { context in
                        ForEach(configuration.configuration.orderedSections) { section in
                            VStack(alignment: .leading, spacing: 20) {
                                if configuration.configuration.sections != nil { Text(section.title).font(.title2.bold()).accessibilityAddTraits(.isHeader) }
                                let cards = section.cardIDs.compactMap { id in configuration.configuration.cards.first { $0.id == id } }
                                #if os(tvOS)
                                televisionGrid(cards: cards, now: context.date)
                                #else
                                LazyVGrid(columns: runtimeColumns, spacing: DashboardStyle.spacing) {
                                    ForEach(cards) { card in configuredCard(card, now: context.date) }
                                }
                                #endif
                            }
                        }
                    }
                    Button("Configure dashboard") { showConfiguration = true }
                        .accessibilityIdentifier("configure-dashboard")
                    if policy.allows(.healthyDemo) {
                        NavigationLink("Healthy demo") { HealthyDemoView() }.accessibilityIdentifier("healthy-demo")
                    }
                    if policy.allows(.scenarioGallery) {
                        NavigationLink("Widget patterns") { WidgetGallery() }.accessibilityIdentifier("widget-patterns")
                    }
                    Button("About & privacy") { showAbout = true }
                        .accessibilityIdentifier("about-privacy")
                    Text("Select a computer for history • Refreshes every 30 seconds")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(DashboardStyle.pagePadding)
            }
            .overlay(alignment: .bottomTrailing) {
                if restoringSession || store.loading || operational.loading {
                    ProgressView(restoringSession ? "Restoring saved sign-in…" : "Refreshing…")
                        .font(.caption).padding(12).background(.regularMaterial, in: Capsule())
                        .padding(DashboardStyle.pagePadding)
                        .allowsHitTesting(false).accessibilityIdentifier("dashboard-refresh-status")
                }
            }
            .background(GeometryReader { geometry in
                Color.clear.onAppear { contentWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, width in contentWidth = width }
            })
            .sheet(isPresented: $showConfiguration) { ConfigurationView(store: configuration, deployment: deployment) }
            .sheet(isPresented: $showAbout) { AboutPrivacyView() }
            #if !os(tvOS)
            .navigationTitle(configuration.configuration.title)
            .toolbar { ToolbarItemGroup(placement: .automatic) { connectionActions } }
            #endif
            .sheet(isPresented: $showConnection) {
                ConnectionView(server: selectedServer, session: session) { server in
                    selectedServer = server
                    savedServerOrigin = server.url.absoluteString
                    synchronizeSession()
                }
            }
        }
        .environment(\.capabilityPolicy, policy)
        .onChange(of: session.revision) { _, _ in synchronizeSession() }
        .onChange(of: scenePhase) { _, phase in
            guard policy.allows(.beszel), phase == .active, didRestoreSession, !showConnection,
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
            if policy.allows(.homepage), ProcessInfo.processInfo.arguments.contains("--import-homepage"), deployment.configuration.boardURL != nil {
                do {
                    let board = try await OperationalClient().fetchConfiguredBoard(deployment: deployment.configuration)
                    if let data = try? board.encoded() { configuration.apply(data) }
                } catch { previewError = String(localized: "Could not import the configured board. Open Configure dashboard to retry.", locale: locale) }
            }
            #endif
        }
        .task(id: "\(deployment.generation)-\(liveSources.map(\.rawValue).joined(separator: ","))-\(scenePhase == .active)") {
            let identity = "\(deployment.generation)-\(liveSources.map(\.rawValue).joined(separator: ","))"
            if activeSourceIdentity != identity {
                operational.reset()
                activeSourceIdentity = identity
            }
            guard scenePhase == .active else { return }
            await operational.poll(sources: liveSources)
        }
        .task(id: "\(store.generation)-\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            guard policy.allows(.beszel) else { return }
            await store.poll()
        }
    }
    @ViewBuilder private var connectionActions: some View {
                        Button(session.client == nil ? String(localized: "Connect", locale: locale) : String(localized: "Disconnect and forget", locale: locale)) {
                            if session.client == nil { showConnection = true }
                            else { Task { await session.disconnect() } }
                        }
                        .disabled(!policy.allows(.beszel) || restoringSession || session.working)
                        .accessibilityIdentifier("connection")
                        .accessibilityHint(session.client == nil ? String(localized: "Sign in to replace computer demo data with Beszel metrics", locale: locale) : String(localized: "Forgets the saved Beszel session. Homepage sources continue refreshing", locale: locale))
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            guard !store.loading, !operational.loading else { return }
                            Task {
                                async let hosts: Void = refreshHosts()
                                async let summaries: Void = operational.refresh(sources: liveSources)
                                _ = await (hosts, summaries)
                            }
                        }
                            #if os(macOS)
                            .keyboardShortcut("r", modifiers: .command)
                            #endif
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
        if let client = session.client { store.use(client, demo: false) }
        else { useDemo() }
    }
    private var hasHostCards: Bool {
        configuration.configuration.cards.contains { $0.type == "hosts" && $0.binding.source == "beszel" && policy.resolve(card: $0, source: nil) == nil }
    }
    private var sourceSummary: String {
        if hasHostCards && !store.isDemo && store.lastSuccess == nil {
            return liveSources.isEmpty
                ? String(localized: "Connecting • Waiting for Beszel metrics", locale: locale)
                : String(localized: "Waiting for Beszel metrics • Other sources configured", locale: locale)
        }
        if hasHostCards {
            if !liveSources.isEmpty {
                return store.isDemo ? String(localized: "Demo computers • Other sources configured", locale: locale) : String(localized: "Beszel and other sources configured", locale: locale)
            }
            return store.isDemo ? String(localized: "DEMO • Sample data, not live metrics", locale: locale) : String(localized: "LIVE • Beszel", locale: locale)
        }
        return liveSources.isEmpty ? String(localized: "Cards identify their data source below", locale: locale) : String(localized: "Sources configured • Status shown on each card", locale: locale)
    }
    private var liveSources: [OperationalSource] {
        configuration.configuration.cards.compactMap { card in
            let source = deployment.configuration.source(id: card.binding.source)
            return policy.resolve(card: card, source: source) == nil ? source : nil
        }
    }
    private var runtimeColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : min(configuration.configuration.columns, max(1, Int((contentWidth - DashboardStyle.pagePadding * 2) / DashboardStyle.minimumCardWidth)))
        return Array(repeating: GridItem(.flexible(), spacing: DashboardStyle.spacing), count: count)
    }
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
            guard policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) == nil, card.type == "hosts", card.binding.source == "beszel" else {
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
    private func televisionGrid(cards: [DashboardConfiguration.Card], now: Date) -> some View {
        let cells = televisionCells(for: cards)
        let columns = runtimeColumns.count
        let width = max(1, (contentWidth - DashboardStyle.pagePadding * 2 - DashboardStyle.spacing * CGFloat(columns - 1)) / CGFloat(columns))
        // Eager cells retain offscreen focus candidates. A flat identity scope
        // also preserves a card's navigation state when it moves between rows.
        return TelevisionCardLayout(columns: columns, cellWidth: width, spacing: DashboardStyle.spacing, direction: layoutDirection) {
            ForEach(cells) { cell in
                configuredCard(cell.card, now: now).frame(width: width, alignment: .topLeading)
            }
        }
    }
    #endif
    @ViewBuilder private func configuredCard(_ card: DashboardConfiguration.Card, now: Date) -> some View {
        if let reason = policy.resolve(card: card, source: deployment.configuration.source(id: card.binding.source)) {
            WidgetCard(snapshot: .init(config: .init(id: card.id, title: card.title ?? card.type, family: .unsupported, source: "Feature availability"), value: .unsupported(reason), sampledAt: nil), now: now)
        } else if card.type == "hosts", card.binding.source == "beszel" {
            let hosts = store.hosts.filter { card.binding.hostId == nil || $0.id == card.binding.hostId }
            ForEach(hosts) { host in
                NavigationLink { HostDetailView(store: store, hostID: host.id, visibleMetricIDs: card.binding.fieldKeys, configurationNotice: card.notice) } label: {
                    VStack(alignment: .leading) {
                        if let title = card.title { Text(title).font(.headline) }
                        if let notice = card.notice { Text(notice).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                        if card.presentationDensity == .compact {
                            Text(host.name).font(.headline)
                            Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale)) • RAM \(MetricFormatting.percent(host.memory, locale: locale))")
                            Text("\(localizedHostStatus(host.status, locale: locale)) • \(host.isStale(at: now) || store.error != nil ? String(localized: "Stale", locale: locale) : host.status == "up" ? String(localized: "Current", locale: locale) : String(localized: "Last known sample", locale: locale))").font(.caption)
                        } else {
                            HostCard(host: host, now: now, interrupted: store.error != nil)
                            if card.presentationDensity == .detailed {
                                Text("Memory: \(MetricFormatting.value(host.metrics?.memoryUsedBytes, unit: .gibibytes, locale: locale)) • Disk: \(MetricFormatting.value(host.metrics?.diskUsedBytes, unit: .gibibytes, locale: locale))").font(.caption)
                                Text("Uptime: \(MetricFormatting.uptime(host.uptimeSeconds, locale: locale))").font(.caption)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.dashboardCardStyle().accessibilityIdentifier("host-\(host.id)")
                    .accessibilityHint("Opens CPU and memory history")
            }
            if hosts.isEmpty {
                if store.loading || restoringSession {
                    LoadingDashboardCard(title: "Loading computer", compact: card.presentationDensity == .compact)
                } else if card.binding.hostId != nil { Text("Configured host is not visible").foregroundStyle(.orange) }
            }
        } else {
            if deployment.configuration.source(id: card.binding.source) != nil && operational.snapshots[card.binding.source] == nil {
                LoadingDashboardCard(title: card.title ?? "Loading source", compact: card.presentationDensity == .compact)
            } else {
                WidgetCard(snapshot: configuredSnapshot(card), now: now, compact: card.presentationDensity == .compact, configurationNotice: card.notice)
            }
        }
    }
    private func configuredSnapshot(_ card: DashboardConfiguration.Card) -> WidgetSnapshot {
        let example: WidgetSnapshot?
        if deployment.configuration.source(id: card.binding.source) != nil {
            example = operational.snapshots[card.binding.source]
        } else if card.type == "statistics" {
            let examples = HomarrStatisticsExamples.samples(now: fixtureTime)
            example = card.binding.source == "demo:audiobookshelf" ? examples.first : card.binding.source == "demo:jellyfin" ? examples.last : nil
        } else if card.type == "list" && card.binding.source == "demo:services" {
            example = WidgetFixtures.samples(now: fixtureTime).first { $0.config.id == "services" }
        } else { example = nil }
        if let example, case .unsupported = example.value {
            return WidgetSnapshot(config: .init(id: card.id, title: card.title ?? example.config.title,
                family: .unsupported, source: example.config.source, provenance: example.config.provenance),
                value: example.value, sampledAt: example.sampledAt, issue: example.issue,
                sourceIsStale: example.sourceIsStale, sourceDocument: example.sourceDocument, failedResponse: example.failedResponse)
        }
        guard let example, example.config.family.rawValue == card.type else {
            return WidgetSnapshot(config: .init(id: card.id, title: card.title ?? card.type, family: .unsupported, source: card.binding.source, provenance: example?.config.provenance ?? deployment.configuration.source(id: card.binding.source).map { $0.provenance ?? .live } ?? (["demo:audiobookshelf", "demo:jellyfin", "demo:services"].contains(card.binding.source) ? .fixture : .live)), value: .unsupported(card.notice ?? String(localized: "No native provider for this type and binding.", locale: locale)), sampledAt: nil, issue: .unsupported, sourceDocument: example?.sourceDocument, failedResponse: example?.failedResponse)
        }
        let value: WidgetValue
        if case .statistics(let statistics) = example.value {
            value = .statistics(card.selectStatistics(statistics))
        } else if case .list(let items) = example.value {
            let keys = card.binding.fieldKeys ?? items.map(\.id)
            value = .list(keys.map { key in
                let item = items.first { $0.id == key }
                return StatusItem(id: key, title: card.binding.fieldLabels?[key] ?? item?.title ?? key,
                                  detail: item?.detail ?? String(localized: "Field unavailable", locale: locale), state: item?.state ?? String(localized: "Unknown", locale: locale))
            })
        } else if case .timeSeries(let items) = example.value {
            let keys = card.binding.fieldKeys ?? items.map(\.id)
            value = .timeSeries(keys.map { key in
                let item = items.first { $0.id == key }
                return TimeSeriesItem(id: key, title: card.binding.fieldLabels?[key] ?? item?.title ?? key,
                                      unit: item?.unit ?? "", points: item?.points ?? [])
            })
        } else if case .health(let items) = example.value {
            let keys = card.binding.fieldKeys ?? items.map(\.id)
            value = .health(keys.map { key in
                let item = items.first { $0.id == key }
                return HealthItem(id: key, title: card.binding.fieldLabels?[key] ?? item?.title ?? key,
                                  detail: item?.detail ?? String(localized: "Field unavailable", locale: locale),
                                  state: item?.state ?? .unknown)
            })
        } else if case .gauges(let items) = example.value {
            let keys = card.binding.fieldKeys ?? items.map(\.id)
            value = .gauges(keys.map { key in
                let item = items.first { $0.id == key }
                return GaugeItem(id: key, title: card.binding.fieldLabels?[key] ?? item?.title ?? key,
                                 value: item?.value, unit: item?.unit ?? "",
                                 minimum: item?.minimum ?? 0, maximum: item?.maximum ?? 1)
            })
        } else { value = example.value }
        return WidgetSnapshot(config: .init(id: card.id, title: card.title ?? example.config.title, family: example.config.family, source: example.config.source, staleAfter: example.config.staleAfter, provenance: example.config.provenance), value: value, sampledAt: example.sampledAt, issue: example.issue, sourceIsStale: example.sourceIsStale, sourceDocument: example.sourceDocument, failedResponse: example.failedResponse)
    }
    private func useDemo() { store.use(FixtureProvider(scenario: scenario, now: Date()), demo: true) }
}
private struct LoadingDashboardCard: View {
    let title: String
    let compact: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title).font(.title2.bold())
            ForEach(0..<(compact ? 2 : 3), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(height: 28)
            }
            Text("Waiting for first sample").font(.caption).foregroundStyle(.secondary)
        }
        .padding(DashboardStyle.cardPadding)
        .frame(maxWidth: .infinity, minHeight: compact ? 180 : 320, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

struct HostCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let host: HostSnapshot
    let now: Date
    let interrupted: Bool
    var stale: Bool { interrupted || host.isStale(at: now) }
    var body: some View {
        VStack(alignment: .leading, spacing: DashboardStyle.spacing) {
            adaptiveLayout {
                Image(systemName: host.name.contains("Mini") ? "macmini" : "desktopcomputer").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(host.name).font(.title2).bold().fixedSize(horizontal: false, vertical: true)
                Spacer()
                Label(localizedHostStatus(host.status, locale: locale), systemImage: host.status == "up" ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.caption).foregroundStyle(host.status == "up" && !stale ? .green : .orange)
            }
            adaptiveLayout {
                metric("CPU", value: MetricFormatting.percent(host.cpu, locale: locale))
                metric("RAM", value: MetricFormatting.percent(host.memory, locale: locale))
                metric("DISK", value: MetricFormatting.percent(host.disk, locale: locale))
            }
            Divider()
            adaptiveLayout {
                Label(MetricFormatting.network(host.bytesPerSecond, locale: locale), systemImage: "network")
                Spacer()
                Text(stale ? String(localized: "STALE • Last known", locale: locale) : host.status == "up" ? String(localized: "Current sample", locale: locale) : String(localized: "Last known sample", locale: locale))
                    .foregroundStyle(stale ? .orange : .secondary)
            }.font(.caption)
            if let date = host.sampledAt {
                Text("Sample: \(MetricFormatting.timestamp(date, locale: locale))").font(.caption2).foregroundStyle(.secondary)
            } else { Text("Sample time unavailable").font(.caption2).foregroundStyle(.orange) }
        }
        .padding(DashboardStyle.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
    private var adaptiveLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
    }
    private func metric(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(DashboardStyle.metric).monospacedDigit().fixedSize(horizontal: false, vertical: true)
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
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(host.name).font(.largeTitle).bold().accessibilityAddTraits(.isHeader)
                        Text(isDemo ? String(localized: "DEMO HISTORY", locale: locale) : String(localized: "BESZEL HISTORY", locale: locale)).foregroundStyle(.secondary)
                    }
                    TimelineView(.periodic(from: .now, by: 10)) { context in
                        HostCard(host: host, now: presentationDate ?? context.date, interrupted: error != nil)
                    }
                    if let error { Text(error).foregroundStyle(.orange) }
                    if let configurationNotice { Text(configurationNotice).font(.caption).foregroundStyle(.secondary) }
                    NavigationLink("Detailed metrics") {
                        HostMetricsDetail(host: host, visibleMetricIDs: visibleMetricIDs, isDemo: isDemo, interrupted: error != nil, presentationDate: presentationDate)
                    }.accessibilityIdentifier("detailed-metrics")
                    Text("CPU & memory • Latest \(host.history.count) samples").font(.title3).accessibilityAddTraits(.isHeader)
                    if host.history.isEmpty {
                        Text("No history available for this host.").foregroundStyle(.secondary)
                    } else {
                        Chart {
                            ForEach(MetricSeries.oneMinutePoints(from: host.history, value: { $0.cpu })) { point in
                                LineMark(x: .value("Time", point.date), y: .value("Percent", point.value), series: .value("Segment", "CPU-\(point.segment)")).foregroundStyle(by: .value("Metric", "CPU"))
                                PointMark(x: .value("Time", point.date), y: .value("Percent", point.value)).foregroundStyle(by: .value("Metric", "CPU"))
                            }
                            ForEach(MetricSeries.oneMinutePoints(from: host.history, value: { $0.memory })) { point in
                                LineMark(x: .value("Time", point.date), y: .value("Percent", point.value), series: .value("Segment", "RAM-\(point.segment)")).foregroundStyle(by: .value("Metric", "RAM"))
                                PointMark(x: .value("Time", point.date), y: .value("Percent", point.value)).foregroundStyle(by: .value("Metric", "RAM"))
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .chartYAxisLabel("Usage %").frame(height: 280)
                        .accessibilityLabel("CPU and memory history, \(host.history.count) samples")
                    }
                }.padding(DashboardStyle.pagePadding)
        }.navigationTitle("History")
    }
}
struct ConnectionView: View {
    @Environment(\.locale) private var locale
    let session: BeszelSessionCoordinator
    let connected: (ServerAddress) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var serverText: String
    @State private var email = ""
    @State private var password = ""
    @State private var remember = true
    @State private var working = false
    @State private var error: String?
    @State private var loginTask: Task<Void, Never>?
    init(server: ServerAddress?, session: BeszelSessionCoordinator, connected: @escaping (ServerAddress) -> Void) {
        self.session = session
        self.connected = connected
        _serverText = State(initialValue: server?.url.absoluteString ?? "")
    }
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 24) {
            Text("Connect to Beszel").font(.largeTitle).bold().accessibilityAddTraits(.isHeader)
            Text("Use your existing Beszel account. Private servers require access to their network.")
            TextField("Beszel server URL", text: $serverText).autocorrectionDisabled().disabled(working)
                #if !os(macOS)
                .textInputAutocapitalization(.never).keyboardType(.URL)
                #endif
                .accessibilityIdentifier("beszel-server")
            Text((try? ServerAddress(serverText))?.url.scheme == "http" ? String(localized: "HTTP sends your password and session token without TLS. Use a network you trust; HTTPS is recommended.", locale: locale) : String(localized: "Credentials go only to the server shown above. HTTPS is recommended. Other sources connect separately.", locale: locale)).font(.callout).foregroundStyle(.secondary)
            TextField("Email", text: $email).textContentType(.username)
                #if !os(macOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
                #endif
                .autocorrectionDisabled().disabled(working)
                .accessibilityLabel("Beszel account email")
            SecureField("Password", text: $password).textContentType(.password).disabled(working)
            Toggle("Remember on this device", isOn: $remember).disabled(working)
                .accessibilityIdentifier("remember-beszel-session")
            Text("Remember stores only a server-scoped session token in this device’s Keychain. Your password is never saved. Turn this off to sign in for this app session only.").font(.caption).foregroundStyle(.secondary)
            if let sessionError = session.error { Text(sessionError).foregroundStyle(.orange) }
            if let error { Text(error).foregroundStyle(.orange) }
            if working { ProgressView("Connecting…") }
            HStack {
                Button("Connect") {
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
                                dismiss()
                            }
                        } catch {
                            guard !Task.isCancelled else { return }
                            self.error = (error as? DashboardError)?.localizedDescription ?? String(localized: "Unable to connect.", locale: locale)
                        }
                    }
                }.disabled(working || email.isEmpty || password.isEmpty)
                    .accessibilityIdentifier("sign-in-submit")
                Button("Cancel", role: .cancel) { loginTask?.cancel(); session.cancelPending(); password = ""; dismiss() }
                    .accessibilityIdentifier("sign-in-cancel")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }
        }.padding(DashboardStyle.pagePadding).frame(maxWidth: 900)
        }.frame(maxWidth: .infinity)
        #if os(macOS)
        .frame(minWidth: 580, minHeight: 480)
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
}
struct AboutPrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("About & privacy").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"))")
                    .font(.caption).foregroundStyle(.secondary)
                section("Understand your data", "Computers show sample data until you connect or a saved Beszel sign-in is restored. Connect signs in to the server you enter. Homepage cards connect separately and show their own source, freshness, and authorization state.")
                section("Credentials and connections", "Remember on this device saves only a server-scoped Beszel session token in this device’s Keychain. Passwords are never saved. Disconnect and forget removes the saved sign-in and returns computers to demo data. It does not stop Homepage requests. To stop summary requests, use Configure dashboard, Configure sources, then Remove sources.")
                section("Saved on this device", "Your last valid dashboard and source configurations, and the selected Beszel server address, are saved locally. Reset replaces only the dashboard layout. The configuration download URL is not saved. Do not paste passwords or tokens into configuration JSON.")
                section("When a source is unavailable", "Check that this device can reach your private network, then use Refresh. Each card identifies stale or unavailable data. Source authorization must be configured at that service; signing in to Beszel does not authorize Homepage integrations.")
                Button("Close") { dismiss() }.accessibilityIdentifier("about-close")
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
            }.padding(DashboardStyle.pagePadding).frame(maxWidth: 900, alignment: .leading)
        }
        #if os(macOS)
        .frame(minWidth: 580, minHeight: 480)
        #endif
    }
    private func section(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        #if os(tvOS)
        .focusable()
        #endif
    }
}

func percent(_ value: Double?) -> String { MetricFormatting.percent(value) }
func network(_ value: Double?) -> String { MetricFormatting.network(value) }
#Preview("Dashboard · Light") { DashboardView().preferredColorScheme(.light) }
#Preview("Dashboard · Dark") { DashboardView().preferredColorScheme(.dark) }
#Preview("Dashboard · Accessible text") { DashboardView().environment(\.dynamicTypeSize, .accessibility3) }
#Preview("Stale card") {
    HostCard(host: HostSnapshot(id: "preview", name: "Sample computer", status: "up", sampledAt: .distantPast, cpu: 23, memory: 45, disk: 62, bytesPerSecond: nil, history: []), now: .now, interrupted: false).padding(60)
}

enum DashboardStyle {
    #if os(tvOS)
    static var headerLayout: AnyLayout { AnyLayout(HStackLayout(alignment: .top, spacing: 20)) }
    static let pagePadding: CGFloat = 64
    static let cardPadding: CGFloat = 32
    static let spacing: CGFloat = 24
    static let metric = Font.title.weight(.semibold)
    static let minimumCardWidth: CGFloat = 580
    #else
    static var headerLayout: AnyLayout { AnyLayout(VStackLayout(alignment: .leading, spacing: 20)) }
    static let pagePadding: CGFloat = 24
    static let cardPadding: CGFloat = 20
    static let spacing: CGFloat = 20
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

private func localizedHostStatus(_ status: String, locale: Locale) -> String {
    switch status {
    case "up": String(localized: "UP", locale: locale)
    case "down": String(localized: "DOWN", locale: locale)
    default: status
    }
}
private extension DemoScenario {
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
