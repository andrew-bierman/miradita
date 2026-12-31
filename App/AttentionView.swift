import SwiftUI

/// One line above the cards, shown only while something needs attention. It opens the full list.
struct AttentionStrip<Destination: View>: View {
    let report: AttentionReport
    @ViewBuilder let destination: () -> Destination
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let first = report.active.first {
            DashboardCardLink(destination: destination) {
                // Side by side, accessibility text sizes squeeze both sentences into narrow columns.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    Image(systemName: first.severity.systemImage)
                        .foregroundStyle(first.severity == .critical ? Color.red : .orange)
                        .accessibilityLabel(first.severity.title(locale: locale))
                    Text("Needs attention: \(report.active.count)").font(.callout.weight(.semibold))
                    Text("\(first.title) • \(first.reasonText(locale: locale))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .dashboardCardSurface(cornerRadius: 12)
                .accessibilityElement(children: .combine)
            }
            .dashboardCardStyle()
            .accessibilityIdentifier("attention-strip")
        }
    }
}

/// What is wrong now, what ended lately, and what the app could not check.
struct AttentionView: View {
    let report: (Date) -> AttentionReport
    let store: DashboardStore
    @Environment(\.locale) private var locale
    #if os(macOS)
    @State private var selected: String?
    @State private var opened: OpenedHost?
    private struct OpenedHost: Identifiable, Hashable { let id: String }
    #endif

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in list(report(context.date)) }
            .navigationTitle("Attention")
            .accessibilityIdentifier("attention-list")
    }

    @ViewBuilder private func list(_ report: AttentionReport) -> some View {
        #if os(macOS)
        List(selection: $selected) { sections(report) }
            .onKeyPress(.return) {
                guard let item = (report.active + report.recent).first(where: { $0.id == selected }), let hostID = item.hostID else { return .ignored }
                opened = OpenedHost(id: hostID)
                return .handled
            }
            .navigationDestination(item: $opened) { host in
                HostDetailView(store: store, hostID: host.id)
                    .background {
                        Button("Back") { opened = nil }
                            .keyboardShortcut("[", modifiers: .command)
                            .opacity(0).accessibilityHidden(true)
                    }
            }
        #else
        List { sections(report) }
        #endif
    }

    @ViewBuilder private func sections(_ report: AttentionReport) -> some View {
        Section {
            if report.isAllClear {
                Label("All clear", systemImage: "checkmark.circle.fill")
                    .remoteReachable().accessibilityIdentifier("attention-all-clear")
            } else if report.active.isEmpty {
                Label("Nothing found, but not everything could be checked", systemImage: "questionmark.circle.fill")
                    .remoteReachable().accessibilityIdentifier("attention-incomplete")
            }
            ForEach(report.active) { item in row(item) }
        } header: { Text("Active") }
        if !report.gaps.isEmpty {
            Section {
                ForEach(report.gaps) { gap in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(gap.title(locale: locale)).font(.headline)
                        Text(gap.causeText(locale: locale)).font(.callout).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .remoteReachable()
                    .accessibilityIdentifier("attention-gap-\(gap.id)")
                }
            } header: { Text("Could not check") }
        }
        if !report.recent.isEmpty {
            Section { ForEach(report.recent) { item in row(item) } } header: { Text("Recent") }
        }
        if !report.hasAlertHistory && !report.gaps.contains(where: { $0.subject == .alerts || $0.subject == .computers }) {
            Section {
                Text("Beszel has recorded no alerts. Set alert limits in Beszel, and its alerts appear here.")
                    .font(.callout).foregroundStyle(.secondary)
                    .remoteReachable().accessibilityIdentifier("attention-no-alerts")
            }
        }
    }

    @ViewBuilder private func row(_ item: AttentionItem) -> some View {
        if let hostID = item.hostID {
            #if os(macOS)
            Button { selected = item.id; opened = OpenedHost(id: hostID) } label: { content(item).contentShape(Rectangle()) }
                .buttonStyle(.plain).tag(item.id).accessibilityIdentifier("attention-\(item.id)")
            #else
            NavigationLink { HostDetailView(store: store, hostID: hostID) } label: { content(item) }
                .accessibilityIdentifier("attention-\(item.id)")
            #endif
        } else {
            content(item).remoteReachable().accessibilityIdentifier("attention-\(item.id)")
        }
    }

    private func content(_ item: AttentionItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.endedAt == nil ? item.severity.systemImage : "checkmark.circle")
                .foregroundStyle(item.endedAt != nil ? Color.secondary : item.severity == .critical ? .red : .orange)
                .accessibilityLabel(item.severity.title(locale: locale))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline)
                Text(item.reasonText(locale: locale)).font(.callout)
                Text(timing(item)).font(.caption).foregroundStyle(.secondary)
                if item.isLastKnown { Text("Last known. The latest check failed.").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func timing(_ item: AttentionItem) -> String {
        func text(_ date: Date) -> String { MetricFormatting.timestamp(date, includeDate: true, locale: locale) }
        guard let started = item.startedAt else { return String(localized: "Start time unknown", locale: locale) }
        guard let ended = item.endedAt else { return String(localized: "Since \(text(started))", locale: locale) }
        return String(localized: "\(text(started)) to \(text(ended))", locale: locale)
    }
}

private extension View {
    /// The Siri Remote scrolls a list by moving focus, so rows without an action need focus too.
    @ViewBuilder func remoteReachable() -> some View {
        #if os(tvOS)
        focusable()
        #else
        self
        #endif
    }
}
