import SwiftUI
import Charts

private struct DashboardCardsInteractiveKey: EnvironmentKey {
    static let defaultValue = true
}
extension EnvironmentValues {
    var dashboardCardsInteractive: Bool {
        get { self[DashboardCardsInteractiveKey.self] }
        set { self[DashboardCardsInteractiveKey.self] = newValue }
    }
}

extension DashboardConfiguration.VisualDensity {
    var titleFont: Font { self == .compact ? .headline : self == .comfortable ? .title2 : .title3 }
    var valueFont: Font { self == .compact ? .title2 : self == .comfortable ? .largeTitle : .title }
    var bodyFont: Font { self == .compact ? .caption : self == .comfortable ? .body : .callout }
    var captionFont: Font { self == .compact ? .caption2 : .caption }
}

/// Presentation mode has no hidden focused control. Edit and VoiceOver use normal links.
struct DashboardCardLink<Destination: View, Content: View>: View {
    @Environment(\.dashboardCardsInteractive) private var interactive
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Content
    var body: some View {
        if interactive { NavigationLink(destination: destination, label: label) }
        else { label().accessibilityElement(children: .combine) }
    }
}

struct DashboardHostChart: View {
    @Environment(\.dashboardVisualDensity) private var visualDensity
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let hostName: String
    let resolution: HostHistoryChartResolution
    let style: HostChartSelection.Style
    let size: WidgetSize?
    let density: DashboardConfiguration.Density
    let isDemo: Bool
    let stale: Bool
    let now: Date
    private var rules: DashboardPresentationRules {
        DashboardPresentationRules(density: density, visualDensity: visualDensity)
    }
    var body: some View {
        Group {
            if size != nil && !dynamicTypeSize.isAccessibilitySize {
                ViewThatFits(in: .vertical) {
                    content(compact: false)
                    content(compact: true)
                }
            } else {
                content(compact: false)
            }
        }
        .padding(size == .small ? 16 : rules.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dashboardCardSurface()
    }
    private func content(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : rules.contentSpacing) {
            Text(title)
                .font(compact ? .headline : visualDensity.titleFont.bold())
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : (compact ? 1 : 2))
            HStack {
                Text(hostName)
                    .font(.caption)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                if isDemo { Text("DEMO DATA").font(.caption2) }
            }.foregroundStyle(.secondary)
            if stale { Label("Last known history", systemImage: "clock").font(.caption).foregroundStyle(.orange) }
            switch resolution {
            case .unavailable(let reason):
                Text(reason).font(.callout).foregroundStyle(.secondary)
            case .available(let series):
                if let sampledAt = series.sampledAt {
                    if !compact && (size == nil || size == .large) {
                        Text("Reported: \(sampledAt.formatted(date: .omitted, time: .standard))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if now.timeIntervalSince(sampledAt) > 120 && !stale {
                        Label(size == .small ? "Old metric sample" : "Metric has not reported recently", systemImage: "clock")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
                if let latest = series.points.last {
                    Text("\(latest.value.formatted(.number.precision(.fractionLength(0...1)))) \(series.unit)")
                        .font((compact ? Font.title3 : visualDensity.valueFont).bold())
                        .fontDesign(.rounded)
                        .monospacedDigit()
                }
                chart(series, compact: compact)
                    .frame(minHeight: size == nil ? 140 : compact || size == .small ? 32 : 60, maxHeight: size == nil ? 140 : .infinity)
            }
        }
    }
    private func chart(_ series: HostHistoryChart, compact: Bool) -> some View {
        Chart(series.points) { point in
            switch style {
            case .line:
                AreaMark(x: .value("Time", point.date), y: .value(series.unit, point.value), series: .value("Segment", point.segment))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.date), y: .value(series.unit, point.value), series: .value("Segment", point.segment))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(.tint)
            case .area:
                AreaMark(x: .value("Time", point.date), y: .value(series.unit, point.value), series: .value("Segment", point.segment))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.38), Color.accentColor.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.date), y: .value(series.unit, point.value), series: .value("Segment", point.segment))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(.tint)
            case .bar:
                BarMark(x: .value("Time", point.date), y: .value(series.unit, point.value))
                    .cornerRadius(3)
                    .foregroundStyle(.tint)
            }
        }
        .chartYScale(domain: series.boundedPercentage ? .automatic(includesZero: true) : .automatic(includesZero: false))
        .chartXAxis(compact || size == .small ? .hidden : .automatic)
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: size == .medium ? 2 : 5)) }
        .chartYAxis(compact || size == .small ? .hidden : .automatic)
        .accessibilityLabel(series.title)
        .accessibilityValue("\(series.points.count) reported samples")
    }
}

struct DashboardHostSummary: View {
    @Environment(\.dashboardVisualDensity) private var visualDensity
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let host: HostSnapshot
    let size: WidgetSize
    let density: DashboardConfiguration.Density
    let stale: Bool
    let isDemo: Bool
    let title: String?
    let notice: String?
    @Environment(\.locale) private var locale
    private var rules: DashboardPresentationRules {
        DashboardPresentationRules(density: density, visualDensity: visualDensity)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: size == .small ? 8 : rules.contentSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title ?? host.name)
                    .font(visualDensity.titleFont.bold())
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                Spacer(minLength: 4)
                if size != .small {
                    StatusBadgePill(
                        text: stale && host.state == .up ? String(localized: "Last known sample", locale: locale) : host.state.title(locale: locale),
                        systemImage: stale && host.state == .up ? "clock.badge.exclamationmark" : host.state.systemImage,
                        tint: stale || host.state != .up ? .orange : .green
                    )
                    .equatable()
                }
            }
            if title != nil {
                Text(host.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            }
            if notice != nil { Text("Configuration notice • see details").font(.caption2).foregroundStyle(.secondary) }
            if size == .small || isDemo {
                HStack {
                    if size == .small {
                        Label(stale && host.state == .up ? String(localized: "Last known sample", locale: locale) : host.state.title(locale: locale),
                              systemImage: stale && host.state == .up ? "clock.badge.exclamationmark" : host.state.systemImage)
                            .foregroundStyle(stale || host.state != .up ? .orange : .secondary)
                    }
                    if isDemo { Text("DEMO DATA").foregroundStyle(.secondary) }
                }.font(.caption2)
            }
            if size == .small {
                Text(MetricFormatting.percent(host.cpu, locale: locale))
                    .font(visualDensity.valueFont.bold()).fontDesign(.rounded).monospacedDigit()
                MetricUtilizationBar(percent: host.cpu, height: 4).equatable()
                Text("CPU • RAM \(MetricFormatting.percent(host.memory, locale: locale))").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 12) {
                    summary("CPU", host.cpu)
                    summary("RAM", host.memory)
                    summary("Disk", host.disk)
                }
                Label(MetricFormatting.network(host.bytesPerSecond, locale: locale), systemImage: "arrow.up.arrow.down")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if size != .medium {
                Chart(MetricSeries.oneMinutePoints(from: host.history, value: { $0.cpu })) { point in
                    AreaMark(x: .value("Time", point.date), y: .value("CPU", point.value), series: .value("Segment", point.segment))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Time", point.date), y: .value("CPU", point.value), series: .value("Segment", point.segment))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .foregroundStyle(.tint)
                }.chartYScale(domain: 0...100).chartXAxis(.hidden).chartYAxis(.hidden)
                    .frame(height: size == .small ? 44 : 160)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(size == .small ? 16 : rules.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dashboardCardSurface()
    }
    private func summary(_ title: LocalizedStringKey, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(MetricFormatting.percent(value, locale: locale))
                .font(.title3.bold()).fontDesign(.rounded).monospacedDigit()
            MetricUtilizationBar(percent: value, height: 4).equatable()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(tvOS)
/// Fixed-size widgets use a shared unit grid; legacy cards keep the existing intrinsic layout.
struct DashboardSizedGrid: Layout {
    let columns: Int
    let unit: CGFloat
    let spacing: CGFloat
    let sizes: [WidgetSize]
    let direction: LayoutDirection
    var rowUnit: CGFloat? = nil

    struct Cache {
        var isValid = false
        var sizes: [WidgetSize] = []
        var columns = 0
        var placements: [WidgetGridPlacement] = []
        var rowCount = 0
    }

    private var rowHeight: CGFloat { rowUnit ?? unit }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.isValid = false
    }

    private func ensurePlacements(in cache: inout Cache) {
        if cache.isValid && cache.columns == columns && cache.sizes == sizes {
            return
        }
        let placed = WidgetGridPlacement.place(sizes: sizes, columns: columns)
        var maxRow = 0
        for position in placed {
            let endRow = position.row + position.span.rows
            if endRow > maxRow { maxRow = endRow }
        }
        cache.sizes = sizes
        cache.columns = columns
        cache.placements = placed
        cache.rowCount = maxRow
        cache.isValid = true
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        ensurePlacements(in: &cache)
        return CGSize(width: CGFloat(columns) * (unit + spacing) - spacing,
                      height: max(0, CGFloat(cache.rowCount) * (rowHeight + spacing) - spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        ensurePlacements(in: &cache)
        for (index, position) in cache.placements.enumerated() where index < subviews.count {
            let column = direction == .rightToLeft ? columns - position.column - position.span.columns : position.column
            subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(column) * (unit + spacing), y: bounds.minY + CGFloat(position.row) * (rowHeight + spacing)), anchor: .topLeading,
                proposal: ProposedViewSize(width: CGFloat(position.span.columns) * (unit + spacing) - spacing,
                                           height: CGFloat(position.span.rows) * (rowHeight + spacing) - spacing))
        }
    }
}
#endif
