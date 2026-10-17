import SwiftUI

/// The editing face represents a grouped host card without changing its source binding.
struct DashboardHostGroupSummary: View {
    let card: DashboardConfiguration.Card
    let hosts: [HostSnapshot]
    let isDemo: Bool
    @Environment(\.locale) private var locale
    private var hostLimit: Int {
        switch card.presentationDensity {
        case .compact: 1
        case .standard: 2
        case .detailed: 3
        }
    }
    var body: some View {
        ViewThatFits(in: .vertical) {
            summary(limit: hostLimit, compact: false)
            summary(limit: 1, compact: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    private func summary(limit: Int, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Text(card.title ?? "Computers").font(compact ? .headline : .title3).lineLimit(1)
            Text("\(hosts.count) computers").font(.caption).foregroundStyle(.secondary)
            if isDemo { Text("DEMO DATA").font(.caption).foregroundStyle(.secondary) }
            ForEach(hosts.prefix(limit)) { host in
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.name).font(.callout).lineLimit(1)
                    Text(host.status == "up" ? "Up" : "Down").font(.caption).foregroundStyle(.secondary)
                    Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale))").font(.caption).monospacedDigit()
                    Text("RAM \(MetricFormatting.percent(host.memory, locale: locale))").font(.caption).monospacedDigit()
                }
            }
        }
    }
}
