import SwiftUI

/// A single draft transaction: the live grid is the editing surface, and only Done persists it.
struct DashboardLayoutEditor<CardContent: View>: View {
    let store: ConfigurationStore
    let hosts: [HostSnapshot]
    let sources: [OperationalSource]
    let snapshots: [String: WidgetSnapshot]
    let policy: CapabilityPolicy
    @ViewBuilder let cardContent: (DashboardConfiguration.Card, DashboardConfiguration) -> CardContent
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsDetailDismiss) private var settingsDetailDismiss
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var draft: DashboardLayoutDraft?
    @State private var error: String?
    @State private var actionCard: DashboardConfiguration.Card?
    @State private var showingActions = false
    @State private var showingCardEditor = false
    @State private var cardToEdit: DashboardConfiguration.Card?
    @State private var cardHadMissingSource = false
    @State private var confirmCardRemoval = false
    @State private var originalSources: [OperationalSource]?
    @State private var showingChart = false
    @State private var chartCard: DashboardConfiguration.Card?
    @State private var showingGridOptions = false
    @State private var showingSections = false
    @State private var showingTitle = false
    @State private var addingChartAfterGrid = false
    @State private var originalLayoutID: String?
    @State private var originalOwnedLayout: DashboardOwnedLayout?
    @State private var displayedColumns = 1
    @FocusState private var focusedCard: String?

    var body: some View {
        GeometryReader { geometry in
            if let draft {
                let rules = DashboardPresentationRules(density: .compact, visualDensity: draft.current.resolvedVisualDensity)
                #if os(tvOS)
                let availableWidth = geometry.size.width - 128
                let minimumCardWidth: Double? = nil
                #else
                let availableWidth = geometry.size.width - 40
                let minimumCardWidth: Double? = DashboardPresentationRules.touchMinimumCardWidth(for: draft.current.resolvedVisualDensity)
                #endif
                let columns = rules.columnCount(availableWidth: availableWidth, requestedColumns: draft.current.columns, isAccessibilitySize: dynamicTypeSize.isAccessibilitySize, minimumCardWidth: minimumCardWidth)
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 32) {
                            if let error {
                                Text(error).foregroundStyle(.orange)
                                    .accessibilityIdentifier("layout-error")
                                    .id("layout-error")
                            }
                            Text(editorGuidance(draft: draft, columns: columns, geometry: geometry.size, rules: rules))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(draft.current.orderedSections) { section in
                                VStack(alignment: .leading, spacing: 16) {
                                    Text(section.title).font(.headline)
                                    #if os(tvOS)
                                    if dynamicTypeSize.isAccessibilitySize {
                                        VStack(alignment: .leading, spacing: 24) {
                                            ForEach(section.cardIDs, id: \.self) { id in
                                                if let card = draft.current.cards.first(where: { $0.id == id }) {
                                                    editingCard(card, configuration: draft.current).fixedSize(horizontal: false, vertical: true)
                                                }
                                            }
                                        }
                                    } else {
                                    DashboardSizedGrid(columns: columns,
                                        unit: gridUnit(columns: columns, geometry: geometry.size, gap: max(48, rules.gridSpacing)),
                                        spacing: max(48, rules.gridSpacing),
                                        sizes: section.cardIDs.compactMap { id in draft.current.cards.first { $0.id == id } }.map { $0.size ?? .medium },
                                        direction: layoutDirection) {
                                            ForEach(section.cardIDs, id: \.self) { id in
                                                if let card = draft.current.cards.first(where: { $0.id == id }) {
                                                    editingCard(card, configuration: draft.current)
                                                }
                                            }
                                        }
                                    }
                                    #else
                                    // Mirror the runtime column ceiling and readable minimum so
                                    // iPhone Duo's inner display gets two columns while compact
                                    // iPhone and Dynamic Type stay one column.
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: columns), spacing: 24) {
                                        ForEach(section.cardIDs, id: \.self) { id in
                                            if let card = draft.current.cards.first(where: { $0.id == id }) {
                                                editingCard(card, configuration: draft.current).frame(minHeight: 260)
                                            }
                                        }
                                    }
                                    #endif
                                }
                            }
                        }
                        // Changing guidance must not shift the grid sideways.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        #if os(tvOS)
                        // Insets keep card focus halos inside the scroll viewport.
                        .padding(.horizontal, 64)
                        .padding(.vertical, 32)
                        #else
                        .padding(20)
                        #endif
                    }
                    #if os(tvOS)
                    // The tvOS bar is transparent; keep scrolled cards from painting behind it.
                    .clipped()
                    #endif
                    .onChange(of: focusedCard) { _, id in
                        if let id { scroll.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: draft.current) { _, _ in
                        if let id = focusedCard { scroll.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: error) { _, value in
                        if value != nil { scroll.scrollTo("layout-error", anchor: .top) }
                    }
                }
                .onAppear { displayedColumns = columns }
                .onChange(of: columns) { _, value in displayedColumns = value }
            }
        }
        .background((draft?.current.resolvedAppearance.backgroundColor ?? .clear).ignoresSafeArea())
        .preferredColorScheme(draft?.current.resolvedAppearance.background == .system ? nil : .dark)
        .editorTitle(store.layouts.first { $0.id == originalLayoutID }?.name ?? "Edit layout")
        #if !os(tvOS)
        // Cancel owns discarding the draft, including when Settings pushed this editor.
        .navigationBarBackButtonHidden(true)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: cancel) { EditorBarLabel("Cancel", systemImage: "xmark") }
                    .editorBarButton(colorScheme)
                    .accessibilityIdentifier("layout-cancel")
            }
            #if !os(macOS)
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Add card", systemImage: "plus", action: addCard)
                    .editorBarButton(colorScheme)
                    .disabled(draft?.isMoving ?? true || (draft?.current.cards.count ?? 0) >= 32)
                    .accessibilityIdentifier("layout-add-card")
                Button("Grid options", systemImage: "slider.horizontal.3", action: openGridOptions)
                    .editorBarButton(colorScheme)
                    .disabled(draft?.isMoving ?? true)
                    .accessibilityIdentifier("layout-grid-options")
                    .accessibilityValue("\(draft?.current.columns ?? 2) columns")
            }
            #endif
            #if os(iOS) && compiler(>=6.4)
            if #available(iOS 27, *) {
                ToolbarItem(placement: .confirmationAction) {
                    layoutSaveButton
                }
                .visibilityPriority(.high)
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    layoutSaveButton
                }
            }
            #else
            ToolbarItem(placement: .confirmationAction) {
                layoutSaveButton
            }
            #endif
        }
        #if os(macOS)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 12) {
                Button("Add card", systemImage: "plus", action: addCard)
                    .disabled(draft?.isMoving ?? true || (draft?.current.cards.count ?? 0) >= 32)
                    .accessibilityIdentifier("layout-add-card")
                Button("Grid options", systemImage: "slider.horizontal.3", action: openGridOptions)
                    .disabled(draft?.isMoving ?? true)
                    .accessibilityIdentifier("layout-grid-options")
                    .accessibilityValue("\(draft?.current.columns ?? 2) columns")
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
        }
        #endif
        .onAppear(perform: load)
        .confirmationDialog(actionCard.map(cardTitle) ?? "Widget", isPresented: $showingActions, titleVisibility: .visible) {
            if let card = actionCard {
                Button("Edit card") { editCard(card) }
                Button("Duplicate card") { duplicate(card) }
                Button("Remove card", role: .destructive) { confirmCardRemoval = true }
                Button("Move") { beginMove(card.id) }
                Button("Small") { resize(.small, card: card) }
                Button("Medium wide") { resize(.medium, card: card) }
                Button("Large") { resize(.large, card: card) }
                Button("Original size") { resize(nil, card: card) }
                Button("Compact details") { setDensity(.compact, card: card) }
                Button("Standard details") { setDensity(.standard, card: card) }
                Button("More details") { setDensity(.detailed, card: card) }
                if card.chart != nil { Button("Customize chart") { chartCard = card; showingChart = true } }
                Button("Cancel", role: .cancel) { focusedCard = card.id }
            }
        }
        .editorPresentation(isPresented: $showingCardEditor) {
            NavigationStack {
                DashboardCardEditor(existing: cardToEdit, sources: sources, hosts: hosts,
                    snapshots: snapshots, configuration: draft?.current ?? store.configuration,
                    sectionID: cardToEdit.flatMap { sectionID(for: $0.id) }, policy: policy,
                    isMissingSource: cardHadMissingSource,
                    save: updateCard)
            }
        }
        .alert("Remove card?", isPresented: $confirmCardRemoval) {
            Button("Remove from layout", role: .destructive, action: removeCard)
                .accessibilityIdentifier("layout-remove-confirm")
            Button("Cancel", role: .cancel) { focusedCard = actionCard?.id }
        } message: {
            Text("Remove this card from the draft. Its source, credentials and import inventory stay saved. Done saves; Cancel discards.")
        }
        .editorPresentation(isPresented: $showingGridOptions, onDismiss: gridOptionsDismissed) {
            NavigationStack {
                List {
                    Button("Dashboard title") { showingTitle = true }
                        .accessibilityIdentifier("layout-title-open")
                    Button("Sections") { showingSections = true }
                        .accessibilityIdentifier("layout-sections-open")
                    NavigationLink {
                        DashboardAppearanceView(appearance: draft?.current.resolvedAppearance ?? .init(),
                            setAppearance: { _ = draft?.setAppearance($0) },
                            reset: { _ = draft?.resetAppearance() })
                    } label: { Label("Appearance", systemImage: "paintpalette") }
                    .accessibilityIdentifier("layout-appearance")
                    Button {
                        _ = draft?.setScreenPaging(!(draft?.current.usesScreenPaging ?? false))
                    } label: {
                        HStack {
                            Text("Fit pages to screen")
                            Spacer()
                            Text(draft?.current.usesScreenPaging == true ? "On" : "Off").foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("layout-screen-paging")
                    .accessibilityValue(draft?.current.usesScreenPaging == true ? "On" : "Off")
                    Section("Text and spacing") {
                        ForEach(DashboardConfiguration.VisualDensity.allCases, id: \.self) { density in
                            Button {
                                _ = draft?.setVisualDensity(density)
                                showingGridOptions = false
                            } label: {
                                HStack {
                                    Text(density.title)
                                    Spacer()
                                    if draft?.current.resolvedVisualDensity == density { Image(systemName: "checkmark") }
                                }
                            }
                            .accessibilityIdentifier("layout-visual-density-\(density.rawValue)")
                            .accessibilityValue(draft?.current.resolvedVisualDensity == density ? "Selected" : "Not selected")
                        }
                    }
                    Section {
                        ForEach(DashboardLayoutDraft.Recommendation.allCases, id: \.self) { recommendation in
                            Button {
                                _ = draft?.applyRecommendation(recommendation)
                                showingGridOptions = false
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(recommendation.title)
                                    Text(recommendation.summary).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityIdentifier("layout-recommendation-\(recommendation.rawValue)")
                        }
                    } header: { Text("Recommended arrangements") }
                      footer: { Text("Enables screen-fitting pages and changes sizes, text and spacing in this draft. All cards and sources stay. Done saves; Cancel discards. Columns adapt to usable screen space, not physical pixel resolution.") }
                    Section("Columns") {
                        ForEach(1...4, id: \.self) { columns in
                            Button("\(columns) columns") { _ = draft?.setColumns(columns); showingGridOptions = false }
                                .accessibilityIdentifier("layout-columns-\(columns)")
                        }
                    }
                    Button("Add host chart") { addingChartAfterGrid = true; showingGridOptions = false }
                        .accessibilityIdentifier("layout-add-chart")
                    #if os(tvOS)
                    Button("Done") { showingGridOptions = false }
                        .accessibilityIdentifier("layout-grid-close")
                    #endif
                }
                .editorTitle(String(localized: "Grid options"))
                #if !os(tvOS)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { showingGridOptions = false } label: { EditorBarLabel("Done", systemImage: "checkmark") }
                            .accessibilityIdentifier("layout-grid-close")
                    }
                }
                #endif
                .navigationDestination(isPresented: $showingTitle) {
                    DashboardTitleEditor(title: draft?.current.title ?? store.configuration.title) {
                        draft?.setTitle($0) ?? false
                    }
                }
                .navigationDestination(isPresented: $showingSections) {
                    DashboardSectionsEditor(configuration: draft?.current ?? store.configuration,
                        add: { draft?.addSection(id: $0, title: $1) ?? false },
                        rename: { draft?.renameSection(sectionID: $0, title: $1) ?? false },
                        move: { draft?.moveSection(sectionID: $0, by: $1) ?? false },
                        remove: { draft?.removeSection(sectionID: $0, destinationSectionID: $1) ?? false })
                }
            }
        }
        .sheet(isPresented: $showingChart) {
            NavigationStack {
                DashboardChartEditor(hosts: hosts, existing: chartCard, save: updateChart)
            }
        }
        #if os(tvOS)
        .onExitCommand(perform: cancel)
        #endif
    }

    private var layoutSaveButton: some View {
        Button(action: save) { EditorBarLabel("Done", systemImage: "checkmark") }
            .editorBarButton(colorScheme)
            .bold()
            .disabled(draft?.isMoving ?? true)
            .accessibilityIdentifier("layout-save")
    }
    private func editingCard(_ card: DashboardConfiguration.Card, configuration: DashboardConfiguration) -> some View {
        DashboardEditingCard(title: cardTitle(card), moving: draft?.selectedCardID == card.id,
            locked: draft?.isMoving == true && draft?.selectedCardID != card.id,
            action: { select(card) }) {
                cardContent(card, configuration).allowsHitTesting(false).accessibilityHidden(true)
            }
            .focused($focusedCard, equals: card.id)
            .id(card.id)
            .accessibilityIdentifier("layout-card-\(card.id)")
            .accessibilityAction(named: "Move") { beginMove(card.id) }
            .accessibilityAction(named: "Move up") { accessibleMove(.up, id: card.id) }
            .accessibilityAction(named: "Move down") { accessibleMove(.down, id: card.id) }
            .accessibilityAction(named: "Move left") { accessibleMove(layoutDirection == .rightToLeft ? .right : .left, id: card.id) }
            .accessibilityAction(named: "Move right") { accessibleMove(layoutDirection == .rightToLeft ? .left : .right, id: card.id) }
            .accessibilityAction(named: "Drop") { _ = draft?.drop(); focusedCard = card.id }
            .accessibilityAction(named: "Cancel move") { _ = draft?.cancelMove(); focusedCard = card.id }
            .accessibilityAction(named: "Small") { resize(.small, card: card) }
            .accessibilityAction(named: "Medium wide") { resize(.medium, card: card) }
            .accessibilityAction(named: "Large") { resize(.large, card: card) }
            #if os(tvOS)
            .onMoveCommand { direction in move(direction) }
            #endif
    }
    #if os(tvOS)
    /// Fits two grid rows (one Large card) with the first section's guidance and headline.
    /// `geometry` already excludes the navigation bar and overscan safe area.
    private func gridUnit(columns: Int, geometry: CGSize, gap: CGFloat) -> CGFloat {
        let width = (geometry.width - 128 - CGFloat(columns - 1) * gap) / CGFloat(columns)
        // Content padding 64 + guidance 30 + spacing 32 + headline 44 + spacing 16 + one row gap.
        let height = (geometry.height - 186 - gap) / 2
        return min(max(1, width), max(160, height))
    }
    #endif
    private func editorGuidance(draft: DashboardLayoutDraft, columns: Int, geometry: CGSize,
                                rules: DashboardPresentationRules) -> String {
        if draft.isMoving { return "Move with the directional pad · Select to drop · Back to cancel move" }
        #if os(tvOS)
        // Match the editor grid's placement and unit calculation. Intrinsic accessibility
        // rows are deliberately excluded: their text-driven height cannot be estimated here.
        if !dynamicTypeSize.isAccessibilitySize {
            let gap = max(48, rules.gridSpacing)
            let unit = gridUnit(columns: columns, geometry: geometry, gap: gap)
            let sections = draft.current.orderedSections
            let gridHeight = sections.reduce(0.0) { height, section in
                let sizes = section.cardIDs.compactMap { id in draft.current.cards.first { $0.id == id } }
                    .map { $0.size ?? .medium }
                let placements = WidgetGridPlacement.place(sizes: sizes, columns: columns)
                let rows = placements.map { $0.row + $0.span.rows }.max() ?? 0
                // Section headline plus its spacing; grid rows use their actual spans.
                return height + 44 + 16 + Double(rows) * unit + Double(max(0, rows - 1)) * gap
            }
            // Vertical content padding, then the guidance row and its spacing.
            let contentHeight = 64 + 30 + 32 + gridHeight + Double(max(0, sections.count - 1)) * 32
            if contentHeight > geometry.height + 1 {
                return draft.current.usesScreenPaging
                    ? "More cards below · Scroll to edit; View uses screen-fitting pages"
                    : "Scrolling layout · Scroll to edit all cards"
            }
        }
        #endif
        return "Select a widget to move, resize or customize"
    }

    private func load() {
        guard draft == nil else { return }
        if store.error != nil { _ = store.reloadSavedLayouts() }
        draft = .init(configuration: store.configuration)
        originalLayoutID = store.activeLayoutID
        originalOwnedLayout = store.ownedLayout
        originalSources = sources
    }
    private func sectionID(for id: String) -> String? {
        draft?.current.sections?.first { $0.cardIDs.contains(id) }?.id
    }
    private func addCard() { cardToEdit = nil; cardHadMissingSource = false; showingCardEditor = true }
    private func editCard(_ card: DashboardConfiguration.Card) {
        cardToEdit = card
        if let draft, let originalOwnedLayout,
           let owned = try? draft.ownedLayout(ownership: originalOwnedLayout.ownership) {
            cardHadMissingSource = owned.ownership.missingSourceCards[card.id] != nil
        } else { cardHadMissingSource = false }
        showingCardEditor = true
    }
    private func updateCard(_ card: DashboardConfiguration.Card, sectionID: String?, explicitRebind: Bool) -> Bool {
        let changed = cardToEdit == nil
            ? draft?.addCard(card, sectionID: sectionID)
            : draft?.updateCard(card, sectionID: sectionID, explicitRebind: explicitRebind)
        guard changed == true else { return false }
        focusedCard = card.id; error = nil
        return true
    }
    private func duplicate(_ card: DashboardConfiguration.Card) {
        let newID = UUID().uuidString
        if draft?.duplicateCard(cardID: card.id, newID: newID, sectionID: sectionID(for: card.id)) == true {
            focusedCard = newID; error = nil
        } else { error = String(localized: "This card could not be duplicated. The draft is unchanged.") }
    }
    private func removeCard() {
        guard let card = actionCard else { return }
        if draft?.removeCard(cardID: card.id) == true {
            focusedCard = draft?.current.cards.first?.id; error = nil
        } else { error = String(localized: "This card could not be removed. The draft is unchanged.") }
    }
    private func select(_ card: DashboardConfiguration.Card) {
        if draft?.selectedCardID == card.id { _ = draft?.drop(); focusedCard = card.id }
        else { actionCard = card; showingActions = true }
    }
    private func beginMove(_ id: String) { if draft?.beginMove(cardID: id) == true { focusedCard = id } }
    private func accessibleMove(_ direction: DashboardLayoutDraft.MoveDirection, id: String) {
        if draft?.isMoving == false { _ = draft?.beginMove(cardID: id) }
        guard draft?.selectedCardID == id else { return }
        _ = draft?.moveSelected(toward: direction, columns: displayedColumns)
        focusedCard = id
    }
    private func resize(_ size: WidgetSize?, card: DashboardConfiguration.Card) {
        _ = draft?.setSize(size, cardID: card.id); focusedCard = card.id
    }
    private func setDensity(_ density: DashboardConfiguration.Density, card: DashboardConfiguration.Card) {
        _ = draft?.setDensity(density, cardID: card.id); focusedCard = card.id
    }
    private func openGridOptions() { showingGridOptions = true }
    private func gridOptionsDismissed() {
        guard addingChartAfterGrid else { return }
        addingChartAfterGrid = false
        chartCard = nil
        showingChart = true
    }
    private func updateChart(_ card: DashboardConfiguration.Card) {
        if draft?.upsertCard(card) != true { error = "The chart could not be updated. Your saved layout is unchanged." }
        focusedCard = card.id
    }
    #if os(tvOS)
    private func move(_ direction: MoveCommandDirection) {
        guard let id = draft?.selectedCardID else { return }
        let move: DashboardLayoutDraft.MoveDirection
        switch direction {
        case .up: move = .up
        case .down: move = .down
        case .left: move = layoutDirection == .rightToLeft ? .right : .left
        case .right: move = layoutDirection == .rightToLeft ? .left : .right
        @unknown default: return
        }
        _ = draft?.moveSelected(toward: move, columns: displayedColumns)
        focusedCard = id
    }
    #endif
    private func closeView() {
        if let settingsDetailDismiss { settingsDetailDismiss() }
        else { dismiss() }
    }
    private func cancel() {
        if let id = draft?.selectedCardID { _ = draft?.cancelMove(); focusedCard = id }
        else { closeView() }
    }
    private func save() {
        guard let draft, let originalLayoutID, originalLayoutID == store.activeLayoutID, draft.original == store.configuration, originalOwnedLayout == store.ownedLayout, originalSources == sources else {
            error = "The saved layout changed while editing. Cancel and reopen to keep the newer changes."; return
        }
        do {
            guard let originalOwnedLayout else { return }
            let candidate = try draft.ownedLayout(ownership: originalOwnedLayout.ownership)
            let confirmation = DashboardImportConfirmation(layoutID: originalLayoutID, original: originalOwnedLayout, sourceGeneration: 0)
            if store.applyImport(candidate, confirmation: confirmation, sourceGeneration: 0) { closeView() }
            else { error = store.error }
        } catch { self.error = "The layout is invalid. Your saved layout is unchanged." }
    }
    private func cardTitle(_ card: DashboardConfiguration.Card) -> String {
        if let title = card.title, !title.isEmpty, title != card.type { return title }
        let host = hosts.first { $0.id == card.binding.hostId }
        if card.type == "hosts" { return host?.name ?? "Computers" }
        if card.type == "hostChart", let selection = card.chart {
            let metric = HostHistoryChartCatalog.series(history: host?.history ?? []).first { $0.id == selection.seriesID }?.title ?? "Saved metric"
            return host.map { "\($0.name) • \(metric)" } ?? "Computer chart • \(metric)"
        }
        return ["statistics": "Statistics", "list": "Activity", "health": "Service health", "gauges": "Resources", "timeSeries": "History", "metrics": "Metrics"][card.type] ?? "Unsupported widget"
    }
}
