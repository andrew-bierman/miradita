import SwiftUI

/// The editing face represents a grouped host card without changing its source binding.
struct DashboardHostGroupSummary: View {
    let card: DashboardConfiguration.Card
    let hosts: [HostSnapshot]
    let isDemo: Bool
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var hostLimit: Int {
        switch card.presentationDensity {
        case .compact: 1
        case .standard: 2
        case .detailed: 3
        }
    }

    private var attentionCount: Int {
        var count = 0
        for host in hosts where host.state != .up {
            count += 1
        }
        return count
    }

    private var singleLineLimit: Int? {
        dynamicTypeSize.isAccessibilitySize ? nil : 1
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                summary(limit: hostLimit, compact: false)
            } else {
                ViewThatFits(in: .vertical) {
                    summary(limit: hostLimit, compact: false)
                    summary(limit: 1, compact: true)
                    minimalSummary
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dashboardGlassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func summary(limit: Int, compact: Bool) -> some View {
        let issues = attentionCount
        return VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.title ?? "Computers")
                    .font(compact ? .headline : .title3)
                    .lineLimit(singleLineLimit)
                if !compact && issues > 0 {
                    Spacer(minLength: 4)
                    StatusBadgePill(
                        text: "\(issues)",
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .orange
                    )
                    .equatable()
                }
            }
            Text("\(hosts.count) computers")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(singleLineLimit)
            if isDemo {
                Text("DEMO DATA")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(singleLineLimit)
            }
            ForEach(hosts.prefix(limit)) { host in
                VStack(alignment: .leading, spacing: 2) {
                    Text(host.name).font(.callout).lineLimit(singleLineLimit)
                    if compact {
                        Text("\(Image(systemName: host.state.systemImage)) \(host.state.title(locale: locale)) · CPU \(MetricFormatting.percent(host.cpu, locale: locale)) · RAM \(MetricFormatting.percent(host.memory, locale: locale))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(singleLineLimit)
                    } else {
                        Label(host.state.title(locale: locale), systemImage: host.state.systemImage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale))")
                            .font(.caption)
                            .monospacedDigit()
                        Text("RAM \(MetricFormatting.percent(host.memory, locale: locale))")
                            .font(.caption)
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private var minimalSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title ?? "Computers").font(.headline).lineLimit(singleLineLimit)
            Text("\(hosts.count) computers").font(.caption).foregroundStyle(.secondary).lineLimit(singleLineLimit)
            if isDemo { Text("DEMO DATA").font(.caption).foregroundStyle(.secondary).lineLimit(singleLineLimit) }
        }
    }
}
