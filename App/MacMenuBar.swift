#if os(macOS)
import AppKit
import SwiftUI

/// The menu bar extra. It reads the same stores as the window and adds no fetching of its own.
struct MiraditaMenuBar: Scene {
    /// No dots: defaults keys containing them are not observed reliably.
    static let preferenceKey = "showsMenuBarExtra"
    let data: DashboardData
    @AppStorage(Self.preferenceKey) private var isInserted = true

    var body: some Scene {
        // The scene writes its insertion state back on every update. Storing an unchanged value
        // rebuilds the scene, which writes again and spins the main thread.
        MenuBarExtra(isInserted: Binding(get: { isInserted }, set: { if $0 != isInserted { isInserted = $0 } })) {
            MenuBarContent(data: data)
        } label: {
            let count = data.attentionReport(at: Date()).active.count
            Image(systemName: count > 0 ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.50percent")
            if count > 0 { Text(verbatim: "\(count)") }
        }
    }
}

private struct MenuBarContent: View {
    let data: DashboardData
    @Environment(\.openWindow) private var openWindow
    @Environment(\.locale) private var locale

    var body: some View {
        let summary = data.menuBarSummary(at: Date(), locale: locale)
        Text(summary.headline)
        rows(summary.alerts, hidden: summary.hiddenAlerts)
        if !summary.computers.isEmpty {
            Section(data.store.isDemo ? "Computers (demo data)" : "Computers") {
                rows(summary.computers, hidden: summary.hiddenComputers)
            }
        }
        if !summary.sources.isEmpty {
            Section("Sources") { rows(summary.sources, hidden: summary.hiddenSources) }
        }
        Divider()
        Button("Refresh Now", systemImage: "arrow.clockwise") { data.refresh() }
        Button("Open Miradita", systemImage: "macwindow") { openMainWindow() }
        Button("Settings…", systemImage: "gearshape") {
            data.settingsRequested = true
            openMainWindow()
        }
        .keyboardShortcut(",", modifiers: .command)
        Divider()
        Button("Quit Miradita", systemImage: "power") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }

    @ViewBuilder private func rows(_ rows: [MenuBarSummary.Row], hidden: Int) -> some View {
        ForEach(rows) { row in
            Button { openMainWindow() } label: {
                Label { Text(verbatim: "\(row.title): \(row.detail)") } icon: { Image(systemName: row.systemImage) }
            }
        }
        if hidden > 0 { Text("\(hidden) more") }
    }

    private func openMainWindow() {
        if data.openWindows == 0 {
            openWindow(id: DashboardData.windowID)
        } else {
            for window in NSApp.windows where window.canBecomeMain {
                window.deminiaturize(nil)
                window.makeKeyAndOrderFront(nil)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}
#endif
