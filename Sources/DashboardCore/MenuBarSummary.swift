import Foundation

/// What the menu bar shows at a glance: problems first, then every computer and source.
public struct MenuBarSummary: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let detail: String
        public let systemImage: String
    }
    public let headline: String
    public let alerts: [Row]
    public let computers: [Row]
    public let sources: [Row]
    /// Rows past the limit, so a long list says that it is cut.
    public let hiddenAlerts: Int, hiddenComputers: Int, hiddenSources: Int

    public init(report: AttentionReport, hosts: [HostSnapshot], sources: [AttentionSource], needsSignIn: Bool = false,
                limit: Int = 8, now: Date, locale: Locale = .current) {
        // A menu grows as wide as its longest row.
        func short(_ text: String) -> String { text.count > 44 ? text.prefix(43) + "…" : text }
        if needsSignIn { headline = String(localized: "Sign in to see your computers", locale: locale) }
        else if !report.active.isEmpty { headline = String(localized: "Needs attention: \(report.active.count)", locale: locale) }
        else if !report.gaps.isEmpty { headline = String(localized: "Not everything could be checked", locale: locale) }
        else { headline = String(localized: "All clear", locale: locale) }
        alerts = report.active.prefix(limit).map {
            Row(id: $0.id, title: short($0.title), detail: $0.reasonText(locale: locale), systemImage: $0.severity.systemImage)
        }
        computers = hosts.prefix(limit).map { host in
            let current = host.state == .up && !needsSignIn && !host.isStale(at: now)
            let cpu = host.cpu.flatMap { $0.isFinite ? ($0 / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale)) : nil }
            let detail = current ? cpu.map { "CPU \($0)" } ?? host.state.title(locale: locale)
                : host.state == .up ? String(localized: "Last known", locale: locale) : host.state.title(locale: locale)
            return Row(id: host.id, title: short(host.name), detail: detail,
                       systemImage: host.state == .up && !current ? "clock" : host.state.systemImage)
        }
        self.sources = sources.prefix(limit).map { source in
            let detail: String, image: String
            switch source.snapshot?.issue {
            case .authentication: (detail, image) = (String(localized: "Needs sign-in", locale: locale), "lock.fill")
            case .unavailable: (detail, image) = (String(localized: "Unavailable", locale: locale), "xmark.octagon.fill")
            case .unsupported: (detail, image) = (String(localized: "Unsupported", locale: locale), "questionmark.circle")
            case nil where source.snapshot == nil: (detail, image) = (String(localized: "Not loaded yet", locale: locale), "clock")
            case nil: (detail, image) = (String(localized: "Reporting", locale: locale), "checkmark.circle")
            }
            return Row(id: source.id, title: short(source.title), detail: detail, systemImage: image)
        }
        hiddenAlerts = max(0, report.active.count - limit)
        hiddenComputers = max(0, hosts.count - limit)
        hiddenSources = max(0, sources.count - limit)
    }
}
