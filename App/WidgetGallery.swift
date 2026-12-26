import SwiftUI
import Charts

struct WidgetGallery: View {
    private let now = Date()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("COMPATIBILITY DEMO • Fixtures only").font(.caption).foregroundStyle(.secondary)
                Text("Shared native cards for metrics, statistics, and status lists. Each card owns its freshness and error state.").foregroundStyle(.secondary)
                #if os(tvOS)
                LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: minimumWidth), alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach(WidgetFixtures.samples(now: now), id: \.config.id) { snapshot in
                        WidgetCard(snapshot: snapshot, now: now, isDemo: true, presentationDate: now)
                    }
                }
                #else
                let samples = WidgetFixtures.samples(now: now)
                // Regular-width inner displays reflow into two columns with the
                // gutter over a fold; compact iPhone and Dynamic Type stay single-column.
                DashboardReflowCardGrid(spacing: 24) {
                    ForEach(samples, id: \.config.id) { snapshot in
                        WidgetCard(snapshot: snapshot, now: now, isDemo: true, presentationDate: now)
                            .dashboardColumn((samples.firstIndex { $0.config.id == snapshot.config.id } ?? 0) % 2)
                    }
                }
                #endif
            }.padding(padding)
        }.editorTitle(String(localized: "Widget patterns"))
    }
    #if os(tvOS)
    private var minimumWidth: CGFloat { 640 }
    #endif
    private var padding: CGFloat {
        #if os(tvOS)
        64
        #else
        20
        #endif
    }
}
private struct DemoPresentation {
    let now = Date()
    let samples: [DemoShowcaseSection]
    let cardsByID: [String: WidgetSnapshot]
    let hostsByID: [String: HostSnapshot]
    let hostChartsByID: [String: DemoHostChart]
    let densitiesByID: [String: DashboardConfiguration.Density]
    let composition: DashboardConfiguration
    init() {
        samples = DemoShowcase.sections(now: now)
        cardsByID = Dictionary(uniqueKeysWithValues: samples.flatMap(\.cards).map { ($0.id, $0) })
        var hosts: [String: HostSnapshot] = [:]
        for card in samples.flatMap(\.cards) {
            if case .metrics(let items) = card.value {
                for host in items { hosts[host.id] = host }
            }
        }
        hostsByID = hosts
        hostChartsByID = Dictionary(uniqueKeysWithValues: samples.flatMap(\.hostCharts).map { ($0.id, $0) })
        let densities: [String: DashboardConfiguration.Density] = samples.reduce(into: [:]) { result, section in
            for (id, density) in section.cardDensities { result[id] = density }
            for chart in section.hostCharts { result[chart.id] = chart.density }
        }
        densitiesByID = densities
        let widgetCards = samples.flatMap(\.cards).map {
            DashboardConfiguration.Card(id: $0.id, type: $0.config.family.rawValue, title: $0.config.title,
                binding: .init(source: $0.id), density: densities[$0.id] ?? .standard, capability: "healthyDemo")
        }
        let chartCards = samples.flatMap(\.hostCharts).map {
            DashboardConfiguration.Card(id: $0.id, type: "hostChart", title: $0.title,
                binding: .init(source: "beszel", hostId: $0.hostID), density: $0.density,
                capability: "healthyDemo", chart: $0.selection, size: $0.size)
        }
        composition = DashboardConfiguration(title: "Healthy demo", columns: 2,
            cards: widgetCards + chartCards,
            sections: samples.map {
                .init(id: $0.id, title: $0.title, cardIDs: $0.cards.map(\.id) + $0.hostCharts.map(\.id))
            })
    }
}
struct HealthyDemoView: View {
    @State private var presentation = DemoPresentation()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @State private var width: CGFloat = 1600
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("DEMO DATA • Synthetic examples only").font(.headline)
                ForEach(presentation.composition.orderedSections) { section in
                    VStack(alignment: .leading, spacing: 20) {
                        Text(section.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(presentation.samples.first { $0.id == section.id }?.subtitle ?? "").font(.callout).foregroundStyle(.secondary)
                        #if os(tvOS)
                        let columns = typeSize.isAccessibilitySize ? 1 : presentation.composition.columns
                        let cellWidth = max(1, (width - DashboardStyle.pagePadding * 2 - DashboardStyle.spacing * CGFloat(columns - 1)) / CGFloat(columns))
                        TelevisionCardLayout(columns: columns, cellWidth: cellWidth, spacing: DashboardStyle.spacing, direction: direction) {
                            ForEach(section.cardIDs, id: \.self) { id in
                                demoItem(id: id).frame(width: cellWidth, alignment: .topLeading)
                            }
                        }
                        .focusSection()
                        #else
                        DashboardReflowCardGrid(spacing: DashboardStyle.spacing) {
                            ForEach(section.cardIDs, id: \.self) { id in
                                demoItem(id: id)
                                    .dashboardColumn((section.cardIDs.firstIndex(of: id) ?? 0) % 2)
                            }
                        }
                        #endif
                    }
                }
                #if !os(iOS)
                Button("Back to Settings") { dismiss() }.accessibilityIdentifier("healthy-demo-back")
                #endif
            }.padding(DashboardStyle.pagePadding)
        }
        #if !os(tvOS)
        .background(DashboardCanvasBackdrop(appearance: DashboardAppearance()))
        #endif
        #if os(tvOS)
        .background(GeometryReader { geometry in
            Color.clear.onAppear { width = geometry.size.width }
                .onChange(of: geometry.size.width) { _, value in width = value }
        })
        #endif
        .editorTitle(String(localized: "Healthy demo", locale: locale))
        .accessibilityIdentifier("healthy-demo-screen")
    }
    @ViewBuilder private func demoItem(id: String) -> some View {
        if let sample = presentation.cardsByID[id] {
            demoCard(sample)
        } else if let chart = presentation.hostChartsByID[id], let host = presentation.hostsByID[chart.hostID] {
            NavigationLink {
                HostHistoryView(host: host, isDemo: true, presentationDate: presentation.now)
                    .accessibilityIdentifier("widget-detail-\(chart.id)")
            } label: {
                DashboardHostChart(
                    title: chart.title,
                    hostName: host.name,
                    resolution: HostHistoryChartProjection.resolve(selection: chart.selection, history: host.history, locale: locale),
                    style: chart.selection.style,
                    size: chart.size,
                    density: chart.density,
                    isDemo: true,
                    stale: false,
                    now: presentation.now
                )
                .accessibilityElement(children: .combine)
            }
            .dashboardCardStyle()
            .accessibilityIdentifier("widget-\(chart.id)")
        }
    }
    @ViewBuilder private func demoCard(_ sample: WidgetSnapshot) -> some View {
        let density = presentation.densitiesByID[sample.id] ?? .standard
        if case .metrics(let hosts) = sample.value, let host = hosts.first {
            NavigationLink {
                HostHistoryView(host: host, isDemo: true, presentationDate: presentation.now)
                    .accessibilityIdentifier("widget-detail-\(sample.id)")
            } label: {
                HostCard(host: host, now: presentation.now, interrupted: false, detailed: density == .detailed, isDemo: true)
                    .accessibilityElement(children: .combine)
            }.dashboardCardStyle().accessibilityIdentifier("widget-\(sample.id)")
        } else {
            WidgetCard(snapshot: sample, now: presentation.now, compact: density == .compact, isDemo: true, presentationDate: presentation.now, density: density)
        }
    }
}

struct WidgetCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dashboardVisualDensity) private var visualDensity
    let snapshot: WidgetSnapshot
    let now: Date
    var compact: Bool = false
    var isDemo: Bool = false
    // Static galleries preserve their chosen freshness; runtime and HTTP fixtures keep aging.
    var presentationDate: Date? = nil
    var configurationNotice: String? = nil
    var showsConfigurationNotice = true
    var widgetSize: WidgetSize? = nil
    var density: DashboardConfiguration.Density? = nil
    private var presentationRules: DashboardPresentationRules { .init(density: density ?? (compact ? .compact : .standard), visualDensity: visualDensity) }
    var body: some View {
        #if os(tvOS)
        DashboardCardLink {
            WidgetDetail(snapshot: snapshot, isDemo: isDemo, presentationDate: presentationDate, configurationNotice: configurationNotice)
        } label: {
            content.accessibilityElement(children: .combine)
        }
        .buttonStyle(.card)
        .accessibilityIdentifier("widget-\(snapshot.id)")
        .accessibilityHint("Opens source status and all reported values")
        .accessibilityValue(seriesSampleCount)
        #else
        content
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("widget-\(snapshot.id)")
        #endif
    }
    private var seriesSampleCount: String {
        guard case .timeSeries(let items) = snapshot.value else { return "" }
        return String(items.map { $0.points.count }.min() ?? 0)
    }
    @ViewBuilder private var content: some View {
        if widgetSize != nil && !dynamicTypeSize.isAccessibilitySize {
            boundedContent
        } else {
            fullContent
        }
    }
    private var boundedLimit: Int {
        switch snapshot.value {
        case .metrics, .timeSeries: 1
        default: widgetSize == .large ? 3 : widgetSize == .medium ? 2 : 1
        }
    }
    /// Sized cards are summaries, not cropped detail screens. The fit fallback keeps
    /// status and the first value readable while all original values stay in Detail.
    private var boundedContent: some View {
        ViewThatFits(in: .vertical) {
            boundedSummary(expanded: true).fixedSize(horizontal: false, vertical: true)
            boundedSummary(expanded: false).fixedSize(horizontal: false, vertical: true)
        }
        .padding(presentationRules.boundedCardPadding(for: widgetSize ?? .small))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dashboardCardSurface()
    }
    private func boundedSummary(expanded: Bool) -> some View {
        let usesCompactHeader = !expanded || widgetSize == .small
        return VStack(alignment: .leading, spacing: presentationRules.boundedContentSpacing(for: widgetSize ?? .small, expanded: expanded)) {
            Text(snapshot.config.title)
                .font(usesCompactHeader ? .headline : visualDensity.titleFont)
                .lineLimit(presentationRules.boundedTitleLineLimit(for: widgetSize ?? .small, expanded: expanded))
                .accessibilityAddTraits(.isHeader)
            if snapshot.config.provenance == .fixture {
                Text("DEMO DATA").font(visualDensity.captionFont).foregroundStyle(.secondary)
            }
            if let issue = snapshot.issue {
                Label(shortIssueText(issue), systemImage: "exclamationmark.triangle.fill")
                    .font(visualDensity.captionFont).foregroundStyle(.orange).lineLimit(1)
            } else if snapshot.failedResponse != nil || snapshot.isStale(at: now) {
                Label(snapshot.sampledAt == nil ? "Time unavailable" : "Last known sample", systemImage: "clock")
                    .font(visualDensity.captionFont).foregroundStyle(.orange).lineLimit(1)
            } else if showsConfigurationNotice && configurationNotice != nil {
                Label("Configuration notice", systemImage: "info.circle").font(visualDensity.captionFont).lineLimit(1)
            }
            boundedValues(limit: expanded ? boundedLimit : 1, compact: !expanded)
            if totalValueCount > (expanded ? boundedLimit : 1) {
                Text("+\(totalValueCount - (expanded ? boundedLimit : 1)) more")
                    .font(visualDensity.captionFont).foregroundStyle(.secondary)
            }
        }
        .font(expanded ? visualDensity.bodyFont : .caption)
        .lineLimit(1)
    }
    @ViewBuilder private func boundedValues(limit: Int, compact: Bool) -> some View {
        switch snapshot.value {
        case .statistics(let values):
            ForEach(Array(values.prefix(limit))) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.label).foregroundStyle(.secondary)
                    primaryValue(widgetStatisticText(item.value, locale: locale) + (item.unit == "count" ? "" : " \(item.unit)"), compact: compact)
                }
            }
        case .list(let values):
            ForEach(Array(values.prefix(limit))) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).bold()
                    Text(item.state).foregroundStyle(.secondary)
                }
            }
        case .health(let values):
            ForEach(Array(values.prefix(limit))) { item in
                WidgetHealthRow(item: item, summary: true, summaryFont: visualDensity.bodyFont, statusFont: visualDensity.captionFont)
            }
        case .gauges(let values):
            ForEach(Array(values.prefix(limit))) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).bold()
                    if let value = item.value {
                        primaryValue("\(widgetStatisticText(.number(value), locale: locale)) \(item.unit)", compact: compact)
                    } else { Text("Unavailable").foregroundStyle(.secondary) }
                    if let fraction = item.fraction {
                        ProgressView(value: fraction).accessibilityHidden(true)
                    }
                }
            }
        case .metrics(let hosts):
            if let host = hosts.first {
                Text(host.name).bold()
                primaryValue("CPU \(MetricFormatting.percent(host.cpu, locale: locale))", compact: compact)
                Text("RAM \(MetricFormatting.percent(host.memory, locale: locale)) • Disk \(MetricFormatting.percent(host.disk, locale: locale))").font(visualDensity.captionFont)
                Group {
                    Chart(host.history) { point in
                        if let cpu = point.cpu { LineMark(x: .value("Time", point.date), y: .value("CPU %", cpu)) }
                    }.chartYScale(domain: 0...100).chartXAxis(.hidden).chartYAxis(.hidden)
                        .frame(height: widgetSize == .large ? 120 : 40).accessibilityHidden(true)
                }
            }
        case .timeSeries(let items):
            if let item = items.first {
                Text(item.title).bold()
                if let latest = item.points.last {
                    primaryValue("\(widgetStatisticText(.number(latest.value), locale: locale)) \(item.unit)", compact: compact)
                    Group {
                        Chart(item.points) { point in
                            LineMark(x: .value("Time", point.date), y: .value(item.unit, point.value),
                                     series: .value("Continuous samples", point.segment))
                        }.chartXAxis(.hidden).chartYAxis(.hidden)
                            .frame(height: widgetSize == .large ? 120 : 40).accessibilityHidden(true)
                    }
                } else { Text("Waiting for sample").foregroundStyle(.secondary) }
            }
        case .unsupported:
            Label("Unsupported widget", systemImage: "square.dashed").foregroundStyle(.secondary)
        }
        if totalValueCount == 0 && snapshot.config.family != .unsupported {
            Text("No reported values").foregroundStyle(.secondary)
        }
    }
    /// Primary values keep their unit. Density changes typography, never chart presence.
    private func primaryValue(_ text: String, compact: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(text).font((compact ? Font.title3 : visualDensity.valueFont).bold()).fontDesign(.rounded).fixedSize()
            Text(text).font(.headline.bold()).fontDesign(.rounded).fixedSize()
            Text(text).font(.body.bold()).fontDesign(.rounded).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
        .accessibilityLabel(text)
    }
    private func shortIssueText(_ issue: WidgetIssue) -> String {
        switch issue {
        case .unavailable: String(localized: "Source unavailable", locale: locale)
        case .authentication: String(localized: "Authorization required", locale: locale)
        case .unsupported: String(localized: "Unsupported source", locale: locale)
        }
    }
    private var fullContent: some View {
        VStack(alignment: .leading, spacing: presentationRules.contentSpacing) {
            Text(snapshot.config.title).font(widgetSize == nil ? .title2.bold() : .headline).accessibilityAddTraits(.isHeader)
            Text(widgetSize != nil && snapshot.config.provenance == .fixture ? String(localized: "DEMO DATA", locale: locale) : widgetSourceLabel(snapshot.config, locale: locale)).font(.caption).foregroundStyle(.secondary)
            if showsConfigurationNotice, let configurationNotice {
                Text(widgetSize == .small ? String(localized: "Configuration notice • see details", locale: locale) : configurationNotice).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            if snapshot.failedResponse != nil { Text("Last known sample").font(.caption).foregroundStyle(.orange) }
            if let issue = snapshot.issue {
                Label(issueText(issue), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                if issue == .authentication && widgetSize == nil {
                    Text("Authorize this integration at its source, then refresh. Beszel sign-in does not authorize other services.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if snapshot.failedResponse == nil && snapshot.config.family != .unsupported && snapshot.isStale(at: now) { Text(snapshot.failedResponse != nil ? "Last known sample" : snapshot.sampledAt == nil ? String(localized: "Sample time unavailable", locale: locale) : String(localized: "Stale sample", locale: locale)).font(.caption).foregroundStyle(.orange) }
            switch snapshot.value {
            case .statistics(let statistics):
                ForEach(Array(statistics.prefix(summaryLimit))) { stat in
                    rowLayout {
                        Text(stat.label).foregroundStyle(.secondary)
                        Spacer()
                        Text(widgetStatisticText(stat.value, locale: locale))
                            .font((widgetSize == .small ? Font.largeTitle : density == .detailed ? Font.title2 : compact ? Font.headline : Font.title3).bold())
                            .fontDesign(.rounded)
                            .monospacedDigit()
                        if stat.unit != "count" { Text(stat.unit).font(.caption).foregroundStyle(.secondary) }
                    }.accessibilityElement(children: .combine)
                }
            case .list(let items):
                ForEach(Array(items.prefix(summaryLimit))) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        rowLayout { Text(item.title).bold(); Spacer(); Text(item.state).foregroundStyle(.secondary) }
                        Text(item.detail).font(.caption).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .combine)
                }
            case .metrics(let hosts):
                ForEach(Array(hosts.prefix(summaryLimit))) { host in
                    Text(host.name).bold()
                    Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale)) • RAM \(MetricFormatting.percent(host.memory, locale: locale)) • Disk \(MetricFormatting.percent(host.disk, locale: locale))")
                    Chart(host.history) { point in
                        if let cpu = point.cpu { LineMark(x: .value("Time", point.date), y: .value("CPU %", cpu)).foregroundStyle(.secondary) }
                    }.chartYScale(domain: 0...100).frame(height: 120)
                }
            case .timeSeries(let items):
                Text(snapshot.config.provenance == .fixture ? String(localized: "Synthetic example history", locale: locale) : String(localized: "Observed this session", locale: locale)).font(.caption).foregroundStyle(.secondary)
                if items.isEmpty { Text("Waiting for the next sample").foregroundStyle(.secondary) }
                ForEach(Array(items.prefix(summaryLimit))) { item in WidgetTimeSeriesRow(item: item) }
            case .health(let items):
                if items.isEmpty { Text("No reported values").foregroundStyle(.secondary) }
                ForEach(Array(items.prefix(summaryLimit))) { item in WidgetHealthRow(item: item) }
            case .gauges(let items):
                if items.isEmpty { Text("No reported values").foregroundStyle(.secondary) }
                ForEach(Array(items.prefix(summaryLimit))) { item in WidgetGaugeRow(item: item) }
            case .unsupported(let description):
                Label("Unsupported widget", systemImage: "square.dashed").font(.headline)
                Text(description).foregroundStyle(.secondary)
            }
            if widgetSize != nil {
                Spacer(minLength: 0)
                if totalValueCount > summaryLimit {
                    Text("+\(totalValueCount - summaryLimit) more").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if widgetSize != .small, let date = snapshot.sampledAt {
                Text("Sample: \(MetricFormatting.timestamp(date, locale: locale))").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .lineLimit(widgetSize == nil ? nil : 2)
        .padding(presentationRules.cardPadding).frame(maxWidth: .infinity, maxHeight: cardMaxHeight, alignment: .topLeading)
        .dashboardCardSurface()
    }
    /// Cards accept their reflow row's tallest height so two-column rows align cleanly.
    private var cardMaxHeight: CGFloat? {
        #if os(tvOS)
        widgetSize == nil ? nil : .infinity
        #else
        .infinity
        #endif
    }
    private var totalValueCount: Int {
        switch snapshot.value {
        case .statistics(let values): values.count
        case .list(let values): values.count
        case .metrics(let values): values.count
        case .timeSeries(let values): values.count
        case .health(let values): values.count
        case .gauges(let values): values.count
        case .unsupported: 0
        }
    }
    private var summaryLimit: Int {
        guard let widgetSize else { return Int.max }
        switch snapshot.value {
        case .metrics, .timeSeries: return widgetSize == .large ? 2 : 1
        default: return widgetSize == .small ? 1 : widgetSize == .medium ? 3 : 6
        }
    }
    private var rowLayout: AnyLayout {
        (dynamicTypeSize.isAccessibilitySize || widgetSize == .small) ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    }
    private func issueText(_ issue: WidgetIssue) -> String {
        switch issue {
        case .unavailable: String(localized: "Source unavailable — use Refresh to retry", locale: locale)
        case .authentication: String(localized: "Source authorization required", locale: locale)
        case .unsupported: String(localized: "This widget is not supported yet", locale: locale)
        }
    }
}

#if os(tvOS)
private struct WidgetDetail: View {
    let snapshot: WidgetSnapshot
    let isDemo: Bool
    let presentationDate: Date?
    let configurationNotice: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    var body: some View {
        List {
            Section("Source and freshness") {
                detailRow { Text(widgetSourceLabel(snapshot.config, locale: locale)) }
                if let issue = snapshot.issue {
                    detailRow {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(issue == .authentication ? String(localized: "Source authorization required", locale: locale) : issue == .unavailable ? String(localized: "Source unavailable", locale: locale) : String(localized: "Unsupported widget", locale: locale))
                            if issue == .authentication {
                                Text("Authorize this integration at its source, then refresh. Beszel sign-in does not authorize other services.")
                            }
                        }
                    }
                }
                if snapshot.config.family != .unsupported {
                detailRow {
                    TimelineView(.periodic(from: .now, by: 10)) { context in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(snapshot.failedResponse != nil ? "Last known sample" : snapshot.sampledAt == nil ? String(localized: "Sample time unavailable", locale: locale) : snapshot.isStale(at: presentationDate ?? context.date) ? String(localized: "Stale sample", locale: locale) : String(localized: "Current sample", locale: locale))
                            if let date = snapshot.sampledAt {
                                Text("Sample: \(MetricFormatting.timestamp(date, includeDate: true, locale: locale))")
                            }
                            Text("Values reflect the reported sample time. Return to the dashboard to check for updates.").font(.caption)
                        }
                    }
                }
                }
            }
            if let configurationNotice {
                Section("Configuration notes") { detailRow { Text(configurationNotice) } }
            }
            if !snapshot.fieldNotices.isEmpty {
                Section("Field availability") {
                    ForEach(snapshot.fieldNotices.keys.sorted(), id: \.self) { key in
                        detailRow {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(key).font(.headline)
                                Text(snapshot.fieldNotices[key] ?? "Unavailable")
                            }
                        }
                    }
                }
            }
            Section("Reported values") {
                switch snapshot.value {
                case .statistics(let statistics):
                    ForEach(statistics) { statistic in
                        detailRow {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(statistic.label).font(.headline)
                                Text("\(widgetStatisticText(statistic.value, locale: locale)) \(statistic.unit)")
                            }
                        }
                    }
                case .list(let items):
                    ForEach(items) { item in
                        detailRow {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.title).font(.headline)
                                Text(item.state)
                                Text(item.detail)
                            }
                        }
                    }
                case .metrics(let hosts):
                    ForEach(hosts) { host in
                        NavigationLink(host.name) { HostMetricsDetail(host: host, isDemo: isDemo || snapshot.config.provenance == .fixture, interrupted: snapshot.issue != nil) }
                    }
                case .timeSeries(let items):
                    detailRow { Text(snapshot.config.provenance == .fixture ? String(localized: "Synthetic example history", locale: locale) : String(localized: "Observed this session", locale: locale)) }
                    if items.isEmpty { detailRow { Text("Waiting for the next sample") } }
                    ForEach(items) { item in detailRow { WidgetTimeSeriesRow(item: item) } }
                case .health(let items):
                    if items.isEmpty { detailRow { Text("No reported values") } }
                    ForEach(items) { item in detailRow { WidgetHealthRow(item: item) } }
                case .gauges(let items):
                    if items.isEmpty { detailRow { Text("No reported values") } }
                    ForEach(items) { item in detailRow { WidgetGaugeRow(item: item) } }
                case .unsupported(let description):
                    detailRow { Text(description) }
                }
            }
            if let failure = snapshot.failedResponse {
                Section("Latest refresh failure") {
                    detailRow { Text("Showing the last known sample. A subsequent request did not supply a usable measurement.") }
                    detailRow { Text(failure.reason ?? "The latest refresh failed.") }
                    detailRow { Text("Failure recorded: \(failure.receivedAt.formatted()) — request time, not measurement time") }
                    if let document = failure.document {
                        if let reason = document.unavailableReason { detailRow { Text(reason) } }
                        if let root = document.root {
                            NavigationLink("Inspect last received failure response") {
                                SourceValueDetail(title: "Last received failure response", value: root)
                            }
                        }
                    }
                }
            }
            if let document = snapshot.sourceDocument {
                Section(snapshot.failedResponse == nil ? "Source data" : "Last known sample data") {
                    detailRow {
                        Text("Source-provided fields, including values not selected for this card. Types and array order are retained. Credential-named values are hidden. This is the same reported snapshot, not a separate live request.")
                    }
                    if let reason = document.unavailableReason {
                        detailRow { Text(reason) }
                    }
                    if let root = document.root {
                        NavigationLink("Inspect source data") {
                            SourceValueDetail(title: "Source data", value: root)
                        }.accessibilityIdentifier("widget-source-data")
                    }
                }
            }
            Button("Back") { dismiss() }.accessibilityIdentifier("widget-detail-back")
        }
        .editorTitle(snapshot.config.title)
        .accessibilityIdentifier("widget-detail-\(snapshot.id)")
    }
    private func detailRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        WidgetDetailRow(content: content())
    }
}
/// Each container opens a native page; large responses do not create a deeply indented TV row.
#endif

struct SourceValueDetail: View {
    private struct IndexedSourceItem: Identifiable {
        let id: String
        let name: String
        let value: SourceValue
    }

    let title: String
    let value: SourceValue
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Section("Source-provided \(value.typeName.lowercased())") {
                switch value {
                case .object(let fields):
                    if fields.isEmpty { WidgetDetailRow(content: Text("Empty object")) }
                    ForEach(fields.enumerated().map { IndexedSourceItem(id: "\($0.offset)-\($0.element.name)", name: $0.element.name, value: $0.element.value) }) { item in
                        sourceRow(name: item.name, value: item.value)
                    }
                case .array(let values):
                    if values.isEmpty { WidgetDetailRow(content: Text("Empty array")) }
                    ForEach(values.enumerated().map { IndexedSourceItem(id: "\($0.offset)", name: "[\($0.offset)]", value: $0.element) }) { item in
                        sourceRow(name: item.name, value: item.value)
                    }
                default:
                    WidgetDetailRow(content: Text(value.displayText))
                }
            }
            #if !os(iOS)
            Button("Back") { dismiss() }
            #endif
        }
        .editorTitle(title)
        .accessibilityIdentifier("source-data-detail")
    }
    @ViewBuilder private func sourceRow(name: String, value: SourceValue) -> some View {
        NavigationLink {
            SourceValueDetail(title: name, value: value)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.headline)
                Text(value.typeName).font(.caption).foregroundStyle(.secondary)
                Text(value.displayText).lineLimit(2)
            }
        }
    }
}
private struct WidgetDetailRow<Content: View>: View {
    let content: Content
    @FocusState private var focused: Bool
    var body: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .accessibilityElement(children: .combine)
            .focusable()
            .focused($focused)
            .background(focused ? Color.primary.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Color.primary : Color.clear, lineWidth: 3) }
    }
}

private func widgetStatisticText(_ value: StatisticValue, locale: Locale) -> String {
        switch value {
        case .number(let number):
            guard number.isFinite else { return String(localized: "Unavailable", locale: locale) }
            return number.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        case .text(let text): return text
        case .boolean(let flag): return flag ? String(localized: "Yes", locale: locale) : String(localized: "No", locale: locale)
        case .missing: return String(localized: "Unavailable", locale: locale)
        }
    }

/// Text and symbols carry state independently of color, including unreported health.
private struct WidgetHealthRow: View {
    let item: HealthItem
    var summary = false
    var summaryFont: Font = .callout
    var statusFont: Font = .caption
    @Environment(\.locale) private var locale
    private var label: String {
        switch item.state {
        case .healthy: String(localized: "Healthy", locale: locale)
        case .warning: String(localized: "Warning", locale: locale)
        case .critical: String(localized: "Critical", locale: locale)
        case .unknown: String(localized: "Unknown", locale: locale)
        }
    }
    private var symbol: String {
        switch item.state {
        case .healthy: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "xmark.octagon.fill"
        case .unknown: "questionmark.circle"
        }
    }
    private var tint: Color {
        switch item.state {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        case .unknown: .secondary
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Text(item.title).font(summary ? summaryFont : .headline)
                Spacer(minLength: 8)
                StatusBadgePill(text: label, systemImage: symbol, tint: tint)
            }
            if !summary && !item.detail.isEmpty { Text(item.detail).font(.caption).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("health-\(item.id)")
    }
}

private struct WidgetGaugeRow: View {
    let item: GaugeItem
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.headline)
            if let value = item.value {
                Text("\(widgetStatisticText(.number(value), locale: locale)) \(item.unit)")
                    .font(.title3.bold()).fontDesign(.rounded).monospacedDigit()
            } else {
                Text("Unavailable").foregroundStyle(.secondary)
            }
            if let fraction = item.fraction {
                MetricUtilizationBar(percent: fraction * 100, height: 6)
                Text("Range: \(widgetStatisticText(.number(item.minimum), locale: locale))–\(widgetStatisticText(.number(item.maximum), locale: locale)) \(item.unit)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gauge-\(item.id)")
    }
}

private struct WidgetTimeSeriesRow: View {
    let item: TimeSeriesItem
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title).font(.headline)
            if let latest = item.points.last {
                Text("\(widgetStatisticText(.number(latest.value), locale: locale)) \(item.unit)")
                    .font(.title3.bold()).fontDesign(.rounded).monospacedDigit()
                Chart(item.points) { point in
                    AreaMark(x: .value("Time", point.date), y: .value(item.unit, point.value),
                             series: .value("Continuous samples", point.segment))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Time", point.date), y: .value(item.unit, point.value),
                             series: .value("Continuous samples", point.segment))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(.tint)
                }
                .frame(height: 180)
                .accessibilityHidden(true)
                Text("Sample: \(MetricFormatting.timestamp(latest.date, includeDate: true, locale: locale))")
                    .font(.caption).foregroundStyle(.secondary)
                if let minimum = item.points.map(\.value).min(), let maximum = item.points.map(\.value).max() {
                    Text("Observed range: \(widgetStatisticText(.number(minimum), locale: locale))–\(widgetStatisticText(.number(maximum), locale: locale)) \(item.unit)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if item.points.count < 2 { Text("Waiting for the next sample").font(.caption).foregroundStyle(.secondary) }
            } else {
                Text("Waiting for the next sample").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("time-series-\(item.id)")
        .accessibilityValue(String(item.points.count))
    }
}

private func widgetSourceLabel(_ config: WidgetConfig, locale: Locale) -> String {
    if config.family == .unsupported { return String(localized: "CONFIGURATION • \(config.source)", locale: locale) }
    switch config.provenance {
    case .fixture: return String(localized: "DEMO DATA • \(config.source)", locale: locale)
    case .live: return String(localized: "LIVE SOURCE • \(config.source)", locale: locale)
    }
}
