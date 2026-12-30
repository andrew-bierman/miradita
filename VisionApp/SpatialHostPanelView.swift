import SwiftUI

/// Spatial glass host card styled for visionOS with curvature yaw, depth elevation, and hover feedback.
struct SpatialHostPanelView: View {
    let host: HostSnapshot
    let pose: SpatialPanelPose?
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStale: Bool {
        host.isStale(at: now)
    }

    private var needsAttention: Bool {
        host.state != .up || isStale
    }

    private var badgeTint: Color {
        if host.state == .down { return .red }
        if needsAttention { return .orange }
        return .green
    }

    private var badgeText: String {
        if host.state == .up && isStale {
            return String(localized: "Stale sample")
        }
        return host.state.title()
    }

    private var badgeIcon: String {
        if host.state == .up && isStale {
            return "clock.badge.exclamationmark"
        }
        return host.state.systemImage
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let yaw = reduceMotion ? 0.0 : (pose?.yawDegrees ?? 0.0)
        let depthZ = reduceMotion ? 0.0 : (pose?.depthZ ?? 0.0)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Label(host.name, systemImage: "desktopcomputer")
                    .font(.title2.bold())
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                Spacer(minLength: 6)
                StatusBadgePill(text: badgeText, systemImage: badgeIcon, tint: badgeTint)
                    .equatable()
            }

            if host.state != .up {
                Text("\(host.state.title()) • \(String(localized: "Last known values"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if isStale {
                Text("Stale sample")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 10) {
                utilizationRow(title: "CPU", percent: host.cpu)
                utilizationRow(title: "Memory", percent: host.memory)
                utilizationRow(title: "Storage", percent: host.disk)
                LabeledContent("Network", value: MetricFormatting.network(host.bytesPerSecond))
                    .monospacedDigit()
            }

            if let date = host.sampledAt {
                Text("Sampled \(MetricFormatting.timestamp(date))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Label("View metrics and history", systemImage: "chevron.right")
                .font(.callout.weight(.medium))
                .foregroundStyle(.tint)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassBackgroundEffect(in: shape)
        .hoverEffect()
        .rotation3DEffect(.degrees(yaw), axis: (x: 0, y: 1, z: 0))
        .offset(z: CGFloat(depthZ))
    }

    private func utilizationRow(title: LocalizedStringKey, percent: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent(title, value: MetricFormatting.value(percent, unit: .percent))
                .monospacedDigit()
            MetricUtilizationBar(percent: percent, height: 5)
                .equatable()
        }
    }
}
