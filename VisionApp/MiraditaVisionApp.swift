import SwiftUI

@main
struct MiraditaVisionApp: App {
    var body: some Scene {
        WindowGroup {
            VisionDashboard().frame(minWidth: 600, minHeight: 450)
        }
        .defaultSize(width: 1_000, height: 700)
        .windowResizability(.contentMinSize)
    }
}

private struct VisionDashboard: View {
    @State private var store = DashboardStore()
    @State private var scenario: DemoScenario = .healthy
    @State private var wallPreset: SpatialWallPreset = .studioWall
    @State private var containerWidth: CGFloat = 1_000
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    private var spatialPlan: SpatialWallPlan {
        let now = Date()
        let elevated = Set(store.hosts.compactMap { host -> String? in
            (host.state != .up || host.isStale(at: now)) ? host.id : nil
        })
        return SpatialWallLayout.plan(
            itemIDs: store.hosts.map(\.id),
            elevatedIDs: elevated,
            availableWidth: max(0, Double(containerWidth) - 64.0),
            configuration: .forPreset(wallPreset),
            accessibilityTextScale: typeSize.isAccessibilitySize
        )
    }

    private var gridColumns: [GridItem] {
        let count = max(1, spatialPlan.columns)
        return Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .top), count: count)
    }

    var body: some View {
        let now = Date()
        let plan = spatialPlan
        let posesByID = Dictionary(plan.panels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Sample computers").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text("Demo data • Live account setup is not available in this visionOS preview.")
                        .foregroundStyle(.secondary)
                    if store.loading { ProgressView("Loading samples") }
                    if store.error != nil {
                        ContentUnavailableView("Simulated connection error", systemImage: "wifi.exclamationmark", description: Text("Choose Healthy in Demo scenes to recover."))
                    } else if store.hosts.isEmpty && !store.loading {
                        ContentUnavailableView("No sample hosts", systemImage: "desktopcomputer", description: Text("Choose another demo scene to view host metrics."))
                    }
                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(store.hosts) { host in
                            NavigationLink {
                                VisionHostDetail(store: store, hostID: host.id)
                            } label: {
                                SpatialHostPanelView(host: host, pose: posesByID[host.id], now: now)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("vision-host-\(host.id)")
                        }
                    }
                }.padding(32)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(newWidth - containerWidth) > 1 {
                    containerWidth = newWidth
                }
            }
            .navigationTitle(AppIdentity.displayName)
            .toolbar {
                ToolbarItem {
                    Menu("Demo scenes", systemImage: "slider.horizontal.3") {
                        Picker("Scene", selection: $scenario) {
                            ForEach(DemoScenario.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                    }
                }
                ToolbarItem {
                    Button("Refresh samples", systemImage: "arrow.clockwise") { Task { await reload() } }.disabled(store.loading)
                }
            }
            .ornament(visibility: .visible, attachmentAnchor: .scene(.bottom)) {
                spatialOrnament(plan: plan, now: now)
            }
            .task(id: scenePhase) { if scenePhase == .active { await reload() } }
            .task(id: scenario) { await reload() }
        }
    }

    private func spatialOrnament(plan: SpatialWallPlan, now: Date) -> some View {
        let upCount = store.hosts.filter { $0.state == .up && !$0.isStale(at: now) }.count
        let attentionCount = max(0, store.hosts.count - upCount)

        return HStack(spacing: 16) {
            if !plan.ornament.compactMetrics {
                Label("\(upCount) healthy", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.green)
                if attentionCount > 0 {
                    Label("\(attentionCount) attention", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                Divider().frame(height: 20)
            }

            Picker("Wall layout", selection: $wallPreset) {
                ForEach(SpatialWallPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)
            .accessibilityLabel("Spatial wall layout")

            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await reload() }
            }
            .labelStyle(.iconOnly)
            .disabled(store.loading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassBackgroundEffect(in: Capsule())
        .accessibilityIdentifier("vision-spatial-ornament")
    }

    private func reload() async {
        store.use(FixtureProvider(scenario: scenario, now: Date()), demo: true)
        await store.refresh()
    }
}

private struct VisionHostDetail: View {
    let store: DashboardStore
    let hostID: String
    var body: some View {
        if let host = store.hosts.first(where: { $0.id == hostID }) {
            HostMetricsDetail(host: host, isDemo: true, interrupted: store.error != nil)
        } else {
            ContentUnavailableView("Host unavailable", systemImage: "desktopcomputer", description: Text("Return to the dashboard and choose another sample host."))
        }
    }
}
