import SwiftUI
import Charts

struct WidgetGallery: View {
    private let now = Date()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                #if os(tvOS)
                Text("Widget patterns").font(.largeTitle.bold())
                #endif
                Text("COMPATIBILITY DEMO • Fixtures only").font(.caption).foregroundStyle(.secondary)
                Text("Shared native cards for metrics, statistics, and status lists. Each card owns its freshness and error state.").foregroundStyle(.secondary)
                LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: minimumWidth), alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach(WidgetFixtures.samples(now: now), id: \.config.id) { snapshot in
                        WidgetCard(snapshot: snapshot, now: now, isDemo: true, presentationDate: now)
                    }
                }
            }.padding(padding)
        }.navigationTitle("Widget patterns")
    }
    private var minimumWidth: CGFloat {
        #if os(tvOS)
        640
        #else
        280
        #endif
    }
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
    let composition: DashboardConfiguration
    init() {
        samples = DemoShowcase.sections(now: now)
        cardsByID = Dictionary(uniqueKeysWithValues: samples.flatMap(\.cards).map { ($0.id, $0) })
        composition = DashboardConfiguration(title: "Healthy demo", columns: 2,
            cards: samples.flatMap(\.cards).map { .init(id: $0.id, type: $0.config.family.rawValue, title: $0.config.title, binding: .init(source: $0.id), capability: "healthyDemo") },
            sections: samples.map { .init(id: $0.id, title: $0.title, cardIDs: $0.cards.map(\.id)) })
    }
}
struct HealthyDemoView: View {
    @State private var presentation = DemoPresentation()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var direction
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 1600
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Healthy demo").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("DEMO DATA • Synthetic examples only").font(.headline)
                ForEach(presentation.composition.orderedSections) { section in
                    VStack(alignment: .leading, spacing: 20) {
                        Text(section.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(presentation.samples.first { $0.id == section.id }?.subtitle ?? "").font(.callout).foregroundStyle(.secondary)
                        #if os(tvOS)
                        let columns = typeSize.isAccessibilitySize ? 1 : presentation.composition.columns
                        let cellWidth = max(1, (width - DashboardStyle.pagePadding * 2 - DashboardStyle.spacing * CGFloat(columns - 1)) / CGFloat(columns))
                        TelevisionCardLayout(columns: columns, cellWidth: cellWidth, spacing: DashboardStyle.spacing, direction: direction) {
                            ForEach(section.cardIDs.compactMap { id in presentation.cardsByID[id] }) { sample in
                                demoCard(sample).frame(width: cellWidth, alignment: .topLeading)
                            }
                        }
                        .focusSection()
                        #else
                        ForEach(section.cardIDs.compactMap { id in presentation.cardsByID[id] }) { demoCard($0) }
                        #endif
                    }
                }
                Button("Back to dashboard") { dismiss() }.accessibilityIdentifier("healthy-demo-back")
            }.padding(DashboardStyle.pagePadding)
        }
        .background(GeometryReader { geometry in
            Color.clear.onAppear { width = geometry.size.width }
                .onChange(of: geometry.size.width) { _, value in width = value }
        })
        .navigationTitle("Healthy demo")
        #if os(tvOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .accessibilityIdentifier("healthy-demo-screen")
    }
    @ViewBuilder private func demoCard(_ sample: WidgetSnapshot) -> some View {
        if case .metrics(let hosts) = sample.value, let host = hosts.first {
            NavigationLink {
                HostHistoryView(host: host, isDemo: true, presentationDate: presentation.now)
                    .accessibilityIdentifier("widget-detail-\(sample.id)")
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("DEMO DATA • Sample data").font(.caption).foregroundStyle(.secondary)
                    HostCard(host: host, now: presentation.now, interrupted: false)
                }.padding(12).accessibilityElement(children: .combine)
            }.dashboardCardStyle().accessibilityIdentifier("widget-\(sample.id)")
        } else {
            WidgetCard(snapshot: sample, now: presentation.now, isDemo: true, presentationDate: presentation.now)
        }
    }
}

struct WidgetCard: View {
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let snapshot: WidgetSnapshot
    let now: Date
    var compact: Bool = false
    var isDemo: Bool = false
    // Static galleries preserve their chosen freshness; runtime and HTTP fixtures keep aging.
    var presentationDate: Date? = nil
    var configurationNotice: String? = nil
    var body: some View {
        #if os(tvOS)
        NavigationLink {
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
    private var content: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 16) {
            Text(snapshot.config.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(widgetSourceLabel(snapshot.config, locale: locale)).font(.caption).foregroundStyle(.secondary)
            if let configurationNotice {
                Text(configurationNotice).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            if snapshot.failedResponse != nil { Text("Last known sample").font(.caption).foregroundStyle(.orange) }
            if let issue = snapshot.issue {
                Label(issueText(issue), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                if issue == .authentication {
                    Text("Authorize this integration at its source, then refresh. Beszel sign-in does not authorize other services.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if snapshot.failedResponse == nil && snapshot.config.family != .unsupported && snapshot.isStale(at: now) { Text(snapshot.failedResponse != nil ? "Last known sample" : snapshot.sampledAt == nil ? String(localized: "No sample available", locale: locale) : String(localized: "Stale sample", locale: locale)).font(.caption).foregroundStyle(.orange) }
            switch snapshot.value {
            case .statistics(let statistics):
                ForEach(statistics) { stat in
                    rowLayout {
                        Text(stat.label).foregroundStyle(.secondary)
                        Spacer()
                        Text(widgetStatisticText(stat.value, locale: locale)).font(.title3.bold()).monospacedDigit()
                        Text(stat.unit).font(.caption)
                    }.accessibilityElement(children: .combine)
                }
            case .list(let items):
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        rowLayout { Text(item.title).bold(); Spacer(); Text(item.state).foregroundStyle(.secondary) }
                        Text(item.detail).font(.caption).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .combine)
                }
            case .metrics(let hosts):
                ForEach(hosts) { host in
                    Text(host.name).bold()
                    Text("CPU \(MetricFormatting.percent(host.cpu, locale: locale)) • RAM \(MetricFormatting.percent(host.memory, locale: locale)) • Disk \(MetricFormatting.percent(host.disk, locale: locale))")
                    Chart(host.history) { point in
                        if let cpu = point.cpu { LineMark(x: .value("Time", point.date), y: .value("CPU %", cpu)).foregroundStyle(.secondary) }
                    }.chartYScale(domain: 0...100).frame(height: 120)
                }
            case .timeSeries(let items):
                Text(snapshot.config.provenance == .fixture ? String(localized: "Synthetic example history", locale: locale) : String(localized: "Observed this session", locale: locale)).font(.caption).foregroundStyle(.secondary)
                if items.isEmpty { Text("Waiting for the next sample").foregroundStyle(.secondary) }
                ForEach(items) { item in WidgetTimeSeriesRow(item: item) }
            case .health(let items):
                if items.isEmpty { Text("No reported values").foregroundStyle(.secondary) }
                ForEach(items) { item in WidgetHealthRow(item: item) }
            case .gauges(let items):
                if items.isEmpty { Text("No reported values").foregroundStyle(.secondary) }
                ForEach(items) { item in WidgetGaugeRow(item: item) }
            case .unsupported(let description):
                Label("Unsupported widget", systemImage: "square.dashed").font(.headline)
                Text(description).foregroundStyle(.secondary)
            }
            if let date = snapshot.sampledAt {
                Text("Sample: \(MetricFormatting.timestamp(date, locale: locale))").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(compact ? 16 : 24).frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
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
                            Text(snapshot.failedResponse != nil ? "Last known sample" : snapshot.sampledAt == nil ? String(localized: "No sample available", locale: locale) : snapshot.isStale(at: presentationDate ?? context.date) ? String(localized: "Stale sample", locale: locale) : String(localized: "Current sample", locale: locale))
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
                Section("Last received failure response") {
                    detailRow { Text("Showing the last known sample. A subsequent request did not supply a usable measurement.") }
                    detailRow { Text(failure.reason ?? "The source reported an authentication or availability failure.") }
                    detailRow { Text("Response received: \(failure.receivedAt.formatted()) — request time, not measurement time") }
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
        .navigationTitle(snapshot.config.title)
        .accessibilityIdentifier("widget-detail-\(snapshot.id)")
    }
    private func detailRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        WidgetDetailRow(content: content())
    }
}
/// Each container opens a native page; large responses do not create a deeply indented TV row.
#endif

struct SourceValueDetail: View {
    let title: String
    let value: SourceValue
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            Section("Source-provided \(value.typeName.lowercased())") {
                switch value {
                case .object(let fields):
                    if fields.isEmpty { WidgetDetailRow(content: Text("Empty object")) }
                    ForEach(fields.indices, id: \.self) { index in
                        sourceRow(name: fields[index].name, value: fields[index].value)
                    }
                case .array(let values):
                    if values.isEmpty { WidgetDetailRow(content: Text("Empty array")) }
                    ForEach(values.indices, id: \.self) { index in
                        sourceRow(name: "[\(index)]", value: values[index])
                    }
                default:
                    WidgetDetailRow(content: Text(value.displayText))
                }
            }
            Button("Back") { dismiss() }
        }
        .navigationTitle(title)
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
            Text(item.title).font(.headline)
            Label(label, systemImage: symbol).foregroundStyle(tint)
            if !item.detail.isEmpty { Text(item.detail).font(.caption).foregroundStyle(.secondary) }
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
                    .font(.title3.bold()).monospacedDigit()
            } else {
                Text("Unavailable").foregroundStyle(.secondary)
            }
            if let fraction = item.fraction {
                ProgressView(value: fraction)
                    .accessibilityHidden(true)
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
                    .font(.title3.bold()).monospacedDigit()
                Chart(item.points) { point in
                    LineMark(x: .value("Time", point.date), y: .value(item.unit, point.value),
                             series: .value("Continuous samples", point.segment))
                    PointMark(x: .value("Time", point.date), y: .value(item.unit, point.value))
                        .symbolSize(18)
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
