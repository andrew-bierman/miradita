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
            minimalSummary
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    private func summary(limit: Int, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Text(card.title ?? "Computers").font(compact ? .headline : .title3).lineLimit(1)
            Text("\(hosts.count) computers").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if isDemo { Text("DEMO DATA").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            ForEach(hosts.prefix(limit)) { host in
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.name).font(.callout).lineLimit(1)
                    if compact {
                        Text("\(Image(systemName: host.state.systemImage)) \(host.state.title(locale: locale)) · CPU \(MetricFormatting.percent(host.cpu, locale: locale)) · RAM \(MetricFormatting.percent(host.memory, locale: locale))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    } else {
                        Label(host.state.title(locale: locale), systemImage: host.state.systemImage).font(.caption).foregroundStyle(.secondary)
                        Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale))").font(.caption).monospacedDigit()
                        Text("RAM \(MetricFormatting.percent(host.memory, locale: locale))").font(.caption).monospacedDigit()
                    }
                }
            }
        }
    }
    private var minimalSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title ?? "Computers").font(.headline).lineLimit(1)
            Text("\(hosts.count) computers").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if isDemo { Text("DEMO DATA").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}
