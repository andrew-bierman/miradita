#if DEBUG
import Foundation
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Invented homelab used only to capture App Store screenshots (`--screenshot <scene>`).
/// Compiled out of Release builds.
public enum ScreenshotScene: String, CaseIterable, Sendable {
    case overview, host, metrics, services, attention

    public static let current: ScreenshotScene? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--screenshot"),
              arguments.indices.contains(flag + 1) else { return nil }
        return ScreenshotScene(rawValue: arguments[flag + 1])
    }()

    public static let sourcePrefix = "shot:"

    public var provider: any DashboardProvider { ScreenshotProvider(troubled: self == .attention, lead: self == .host || self == .metrics ? "forge" : "atlas", now: Date()) }

    @MainActor public var configuration: DashboardConfiguration {
        switch self {
        case .services:
            let cards = [
                ("health", "health", "Health checks"), ("media", "statistics", "Media server"),
                ("downloads", "list", "Downloads"), ("storage", "gauges", "Atlas storage"),
                ("traffic", "timeSeries", "Network traffic"), ("backups", "statistics", "Backups")
            ]
            // No fixed size: every row stays visible instead of collapsing into "+ more".
            return DashboardConfiguration(title: "Services", columns: 3, cards: cards.prefix(Self.isTelevision ? 3 : cards.count).map { id, type, title in
                .init(id: id, type: type, title: title, binding: .init(source: Self.sourcePrefix + id))
            })
        default:
            // One card per computer, so wide screens fill their columns.
            let shown = ScreenshotProvider.machineIDs.prefix(Self.isTelevision ? 4 : 6)
            return DashboardConfiguration(title: "Homelab", columns: Self.isTelevision ? 2 : 3, cards: shown.map {
                .init(id: $0, type: "hosts", binding: .init(source: "beszel", hostId: $0), density: Self.hostDensity)
            })
        }
    }

    private static var isTelevision: Bool {
        #if os(tvOS)
        true
        #else
        false
        #endif
    }
    /// An iPad has room for extra readings on each card.
    @MainActor private static var hostDensity: DashboardConfiguration.Density? {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? .detailed : nil
        #else
        nil
        #endif
    }

    public func snapshot(sourceID: String, now: Date = Date()) -> WidgetSnapshot? {
        guard sourceID.hasPrefix(Self.sourcePrefix) else { return nil }
        let id = String(sourceID.dropFirst(Self.sourcePrefix.count))
        func stat(_ id: String, _ label: String, _ value: Double, _ unit: String = "") -> Statistic {
            .init(id: id, label: label, value: .number(value), unit: unit)
        }
        func card(_ title: String, _ source: String, _ value: WidgetValue) -> WidgetSnapshot {
            WidgetSnapshot(config: .init(id: id, title: title, family: value.family, source: source),
                           value: value, sampledAt: now)
        }
        switch id {
        case "health":
            return card("Health checks", "Homepage", .health([
                .init(id: "jellyfin", title: "Jellyfin", detail: "12 ms", state: .healthy),
                .init(id: "immich", title: "Immich", detail: "21 ms", state: .healthy),
                .init(id: "ha", title: "Home Assistant", detail: "9 ms", state: .healthy),
                .init(id: "paperless", title: "Paperless", detail: "34 ms", state: .healthy),
                .init(id: "pihole", title: "Pi-hole", detail: "3 ms", state: .healthy)
            ]))
        case "media":
            return card("Media server", "Homepage", .statistics([
                stat("movies", "Movies", 1_284), stat("episodes", "Episodes", 9_671),
                stat("albums", "Albums", 612), stat("streams", "Streaming now", 3)
            ]))
        case "downloads":
            return card("Downloads", "Homepage", .list([
                .init(id: "a", title: "debian-13-amd64.iso", detail: "3.1 of 3.9 GiB", state: "79%"),
                .init(id: "b", title: "Open film archive", detail: "11 of 24 GiB", state: "46%"),
                .init(id: "c", title: "ubuntu-26.04.iso", detail: "5.8 GiB", state: "Done")
            ]))
        case "storage":
            return card("Atlas storage", "Homepage", .gauges([
                .init(id: "tank", title: "Tank", value: 71, unit: "%", minimum: 0, maximum: 100),
                .init(id: "media", title: "Media", value: 58, unit: "%", minimum: 0, maximum: 100),
                .init(id: "backup", title: "Backups", value: 34, unit: "%", minimum: 0, maximum: 100)
            ]))
        case "traffic":
            func series(_ id: String, _ title: String, _ base: Double, _ seed: Int) -> TimeSeriesItem {
                .init(id: id, title: title, unit: "MiB/s", points: ScreenshotSignal.values(base: base, swing: base * 0.45, seed: seed, count: 40)
                    .enumerated().map { .init(date: now.addingTimeInterval(Double($0.offset - 39) * 60), value: $0.element) })
            }
            return card("Network traffic", "Homepage", .timeSeries([series("down", "Download", 42, 7), series("up", "Upload", 14, 19)]))
        case "backups":
            return card("Backups", "Homepage", .statistics([
                stat("snapshots", "Snapshots", 214), stat("protected", "Protected", 2.6, "TiB"),
                .init(id: "last", label: "Last run", value: .text("02:00"), unit: ""),
                .init(id: "result", label: "Result", value: .text("Verified"), unit: "")
            ]))
        default:
            return nil
        }
    }
}

#if os(macOS)
public extension ScreenshotScene {
    /// `--screenshot-window <png>`: for an app launched hidden. Moves the window clear of every screen,
    /// then saves the app's own image of it and quits. Nothing is ever visible on a display.
    /// The image has the display's pixel density, so a Retina Mac gives sharper results.
    @MainActor static func captureOffscreenIfRequested() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--screenshot-window"),
              arguments.indices.contains(flag + 1) else { return }
        let output = URL(fileURLWithPath: arguments[flag + 1])
        func fail(_ message: String, _ code: Int32) -> Never {
            NSApp.hide(nil)
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(code)
        }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? await Task.sleep(for: .seconds(1))
        guard let window = NSApp.windows.first(where: { $0.contentView != nil }) else { fail("no window", 2) }
        // Invisible until it is proven to be off every screen.
        window.alphaValue = 0
        // AppKit otherwise drags a titled window back onto the nearest display.
        if let method = class_getInstanceMethod(type(of: window), #selector(NSWindow.constrainFrameRect(_:to:))) {
            let unconstrained: @convention(block) (AnyObject, NSRect, NSScreen?) -> NSRect = { _, frame, _ in frame }
            method_setImplementation(method, imp_implementationWithBlock(unconstrained))
        }
        // Draw the window as the active one without ever taking focus.
        for name in ["_hasActiveAppearance", "_hasKeyAppearance", "hasKeyAppearance", "hasMainAppearance", "isKeyWindow", "isMainWindow"] {
            guard let method = class_getInstanceMethod(type(of: window), NSSelectorFromString(name)) else { continue }
            let always: @convention(block) (AnyObject) -> Bool = { _ in true }
            method_setImplementation(method, imp_implementationWithBlock(always))
        }
        let right = NSScreen.screens.map(\.frame.maxX).max() ?? 0
        let frame = NSRect(x: right + 2_000, y: 0, width: 1_280, height: 800)
        window.setFrame(frame, display: true)
        NSApp.unhideWithoutActivation()
        window.orderBack(nil)
        window.setFrame(frame, display: true)
        try? await Task.sleep(for: .seconds(1))
        if NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) {
            fail("window \(window.frame) still on screens \(NSScreen.screens.map(\.frame))", 3)
        }
        window.alphaValue = 1
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
        try? await Task.sleep(for: .seconds(6))
        // CGWindowListCreateImage is gone from the SDK but still lets a process image its own window.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 | 8)?
                  .takeRetainedValue(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
              (try? png.write(to: output)) != nil else { fail("could not image the window", 4) }
        exit(0)
    }
}
#endif

/// Repeatable, organic-looking samples: two slow waves, jitter and the odd burst.
enum ScreenshotSignal {
    static func values(base: Double, swing: Double, seed: Int, count: Int) -> [Double] {
        (0..<count).map { value(base: base, swing: swing, seed: seed, tick: $0) }
    }
    static func value(base: Double, swing: Double, seed: Int, tick: Int) -> Double {
        let t = Double(tick), s = Double(seed)
        let jitter = sin(t * 12.9898 + s * 78.233) * 43_758.5453
        let noise = jitter - jitter.rounded(.down) - 0.5
        let burst = pow(max(0, sin(t / 6.5 + s * 1.7)), 12)
        return max(1, min(99, base + swing * (0.35 * sin(t / 7 + s) + 0.25 * sin(t / 2.9 + s * 2) + 0.5 * noise + 0.9 * burst)))
    }
}

struct ScreenshotProvider: DashboardProvider {
    let troubled: Bool
    /// The first computer listed, which the detail screenshot opens.
    let lead: String
    let now: Date

    private struct Machine {
        let id, name: String
        let cpu, swing, memory, disk, network: Double
        let ramGiB, diskGiB, uptimeDays: Double
    }
    private static let machines = [
        Machine(id: "atlas", name: "Atlas NAS", cpu: 18, swing: 16, memory: 63, disk: 71, network: 48, ramGiB: 64, diskGiB: 16_384, uptimeDays: 143),
        Machine(id: "forge", name: "Forge", cpu: 61, swing: 30, memory: 74, disk: 46, network: 21, ramGiB: 128, diskGiB: 4_096, uptimeDays: 36),
        Machine(id: "media", name: "Media Mac Mini", cpu: 34, swing: 24, memory: 52, disk: 58, network: 36, ramGiB: 32, diskGiB: 2_048, uptimeDays: 62),
        Machine(id: "home", name: "Home Assistant", cpu: 9, swing: 8, memory: 41, disk: 27, network: 1.4, ramGiB: 8, diskGiB: 256, uptimeDays: 91),
        Machine(id: "gateway", name: "Gateway", cpu: 12, swing: 11, memory: 29, disk: 18, network: 64, ramGiB: 16, diskGiB: 128, uptimeDays: 204),
        Machine(id: "vault", name: "Backup Vault", cpu: 6, swing: 6, memory: 22, disk: 34, network: 3.2, ramGiB: 16, diskGiB: 8_192, uptimeDays: 77)
    ]

    static var machineIDs: [String] { machines.map(\.id) }

    func fetch() async throws -> [HostSnapshot] {
        Self.machines.enumerated().sorted { $0.element.id == lead && $1.element.id != lead }.map { index, machine in
            let down = troubled && machine.id == "vault"
            let sampled = down ? now.addingTimeInterval(-1_260) : now
            let history = Self.samples(machine, seed: index + 1, latest: sampled, count: 60, interval: 60)
            let last = history[history.count - 1], metrics = last.metrics!
            return HostSnapshot(id: machine.id, name: machine.name, status: down ? "down" : "up", sampledAt: sampled,
                cpu: last.cpu, memory: last.memory, disk: metrics.diskPercent,
                bytesPerSecond: metrics.networkUploadBytesPerSecond! + metrics.networkDownloadBytesPerSecond!,
                history: history, metrics: metrics, uptimeSeconds: machine.uptimeDays * 86_400,
                agentVersion: "0.21.0", loadAverage: metrics.loadAverage,
                archive: Archive(index: index, latest: sampled))
        }
    }

    func alerts() async throws -> [HubAlert] {
        guard troubled else { return [] }
        return [
            HubAlert(id: "vault-status", hostID: "vault", name: "Status", value: nil, startedAt: now.addingTimeInterval(-1_200), isActive: true),
            HubAlert(id: "forge-cpu", hostID: "forge", name: "CPU", value: 85, startedAt: now.addingTimeInterval(-540), isActive: true),
            HubAlert(id: "atlas-disk", hostID: "atlas", name: "Disk", value: 70, startedAt: now.addingTimeInterval(-7_200), isActive: true),
            HubAlert(id: "media-memory", hostID: "media", name: "Memory", value: 80, startedAt: now.addingTimeInterval(-2_700), isActive: true),
            HubAlert(id: "home-temp", hostID: "home", name: "Temperature", value: 70, startedAt: now.addingTimeInterval(-4_100), isActive: true),
            HubAlert(id: "vault-disk", hostID: "vault", name: "Disk", value: 90, startedAt: now.addingTimeInterval(-90_000),
                     endedAt: now.addingTimeInterval(-86_000), isActive: false),
            HubAlert(id: "forge-load", hostID: "forge", name: "CPU", value: 85, startedAt: now.addingTimeInterval(-44_000),
                     endedAt: now.addingTimeInterval(-42_900), isActive: false),
            HubAlert(id: "media-temp", hostID: "media", name: "Temperature", value: 75, startedAt: now.addingTimeInterval(-19_000),
                     endedAt: now.addingTimeInterval(-17_500), isActive: false),
            HubAlert(id: "gateway-bandwidth", hostID: "gateway", name: "Bandwidth", value: 90, startedAt: now.addingTimeInterval(-64_000),
                     endedAt: now.addingTimeInterval(-63_100), isActive: false)
        ]
    }

    private struct Archive: HostHistoryArchive {
        let index: Int
        let latest: Date
        func history(of hostID: String, range: HostHistoryRange) async throws -> [MetricPoint] {
            ScreenshotProvider.samples(ScreenshotProvider.machines[index], seed: index + 1, latest: latest,
                count: Int(range.span / range.sampleInterval), interval: range.sampleInterval)
        }
    }

    private static func samples(_ machine: Machine, seed: Int, latest: Date, count: Int, interval: TimeInterval) -> [MetricPoint] {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        return (0..<count).map { tick in
            let cpu = ScreenshotSignal.value(base: machine.cpu, swing: machine.swing, seed: seed, tick: tick)
            let memory = ScreenshotSignal.value(base: machine.memory, swing: 7, seed: seed + 40, tick: tick)
            let load = ScreenshotSignal.value(base: machine.network, swing: machine.network * 0.7, seed: seed + 80, tick: tick)
            let ram = machine.ramGiB * gib, disk = machine.diskGiB * gib
            var metrics = HostMetrics(memoryTotalBytes: ram, memoryUsedBytes: ram * memory / 100,
                memoryCacheBytes: ram * 0.14, swapTotalBytes: 4 * gib, swapUsedBytes: 0.2 * gib,
                diskTotalBytes: disk, diskUsedBytes: disk * machine.disk / 100, diskPercent: machine.disk,
                networkUploadBytesPerSecond: load * 0.25 * mib, networkDownloadBytesPerSecond: load * 0.75 * mib,
                diskReadBytesPerSecond: load * 1.6 * mib, diskWriteBytesPerSecond: load * 0.6 * mib,
                loadAverage: [cpu / 12, machine.cpu / 13, machine.cpu / 14],
                temperaturesCelsius: ["CPU": 36 + cpu * 0.4, "NVMe": 33 + cpu * 0.12])
            metrics.cpuCoreUsagePercent = [-14, 6, -4, 19, -9, 11, 2, -11].map { max(1, min(100, cpu + Double($0))) }
            metrics.cpuBreakdown = .init(userPercent: cpu * 0.72, systemPercent: cpu * 0.23,
                ioWaitPercent: cpu * 0.05, stealPercent: 0, idlePercent: 100 - cpu)
            metrics.containers = [("jellyfin", 0.34, 1.8), ("immich", 0.22, 2.4), ("postgres", 0.11, 0.9), ("caddy", 0.03, 0.2)].map {
                .init(name: $0.0, cpuPercent: cpu * $0.1, memoryBytes: $0.2 * gib,
                      networkUploadBytesPerSecond: load * 0.05 * mib, networkDownloadBytesPerSecond: load * 0.1 * mib)
            }
            return MetricPoint(date: latest.addingTimeInterval(Double(tick - count + 1) * interval),
                               cpu: cpu, memory: memory, metrics: metrics)
        }
    }
}
#endif
