package com.miradita.companion.ui.state

import androidx.lifecycle.ViewModel
import com.miradita.companion.contract.DashboardAppearance
import com.miradita.companion.contract.DashboardConfiguration
import com.miradita.companion.contract.VisualDensity
import com.miradita.companion.contract.WidgetConfig
import com.miradita.companion.contract.WidgetFixtures
import com.miradita.companion.contract.WidgetSnapshot
import com.miradita.companion.contract.WidgetValue
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class ResolvedCardState(
    val card: DashboardConfiguration.Card,
    val title: String,
    val snapshot: WidgetSnapshot?,
    val isStale: Boolean,
)

data class ResolvedSectionState(
    val id: String,
    val title: String,
    val cards: List<ResolvedCardState>,
)

data class DashboardUiState(
    val configuration: DashboardConfiguration,
    val sections: List<ResolvedSectionState>,
    val policy: DashboardViewEditPolicy,
    val settingsVisible: Boolean = false,
    val statusMessage: String? = null,
    val lastEvaluatedMillis: Long = 0L,
    val fleetSummary: FleetSummary = FleetSummary.EMPTY,
    val hostSearchQuery: String = "",
    val attentionOnly: Boolean = false,
    val hostSortMode: HostSortMode = HostSortMode.DEFAULT,
) {
    val hasActiveHostFilter: Boolean
        get() = hostSearchQuery.isNotBlank() || attentionOnly || hostSortMode != HostSortMode.DEFAULT
}

class DashboardViewModel(
    private val clockMillis: () -> Long = { System.currentTimeMillis() },
) : ViewModel() {

    private val initialNow = clockMillis()
    private val initialConfig = DashboardConfiguration.SHOWCASE
    private val initialSnapshots = WidgetFixtures.healthySamples(initialNow)

    private val _uiState = MutableStateFlow(
        buildUiState(
            configuration = initialConfig,
            snapshots = initialSnapshots,
            policy = DashboardViewEditPolicy(mode = DashboardViewMode.VIEW),
            nowMillis = initialNow,
        ),
    )
    val uiState: StateFlow<DashboardUiState> = _uiState.asStateFlow()

    private var currentSnapshots: List<WidgetSnapshot> = initialSnapshots

    fun toggleEditMode() {
        _uiState.update { state ->
            val nextMode = state.policy.toggledOnExit
            state.copy(policy = state.policy.copy(mode = nextMode))
        }
    }

    fun exitEditMode() {
        _uiState.update { state ->
            state.copy(policy = state.policy.copy(mode = state.policy.modeAfterDone))
        }
    }

    fun openSettings() {
        _uiState.update { state ->
            state.copy(
                settingsVisible = true,
                policy = state.policy.copy(modalPresented = true),
            )
        }
    }

    fun closeSettings() {
        _uiState.update { state ->
            state.copy(
                settingsVisible = false,
                policy = state.policy.copy(modalPresented = false),
            )
        }
    }

    fun setColumns(columns: Int) {
        val clamped = columns.coerceIn(1, 4)
        updateConfiguration { it.copy(columns = clamped) }
    }

    fun setVisualDensity(density: VisualDensity) {
        updateConfiguration { it.copy(visualDensity = density) }
    }

    fun setAppearance(appearance: DashboardAppearance) {
        updateConfiguration { it.copy(appearance = appearance) }
    }

    fun setHostSearchQuery(query: String) {
        updateHostFilter { state ->
            Triple(query, state.attentionOnly, state.hostSortMode)
        }
    }

    fun toggleAttentionOnly() {
        updateHostFilter { state ->
            Triple(state.hostSearchQuery, !state.attentionOnly, state.hostSortMode)
        }
    }

    fun cycleHostSortMode() {
        updateHostFilter { state ->
            Triple(state.hostSearchQuery, state.attentionOnly, state.hostSortMode.next())
        }
    }

    fun clearHostFilters() {
        updateHostFilter {
            Triple("", false, HostSortMode.DEFAULT)
        }
    }

    private fun updateHostFilter(
        transform: (DashboardUiState) -> Triple<String, Boolean, HostSortMode>,
    ) {
        val now = clockMillis()
        _uiState.update { state ->
            val (nextQuery, nextAttention, nextSort) = transform(state)
            buildUiState(
                configuration = state.configuration,
                snapshots = currentSnapshots,
                policy = state.policy,
                nowMillis = now,
                settingsVisible = state.settingsVisible,
                statusMessage = state.statusMessage,
                hostSearchQuery = nextQuery,
                attentionOnly = nextAttention,
                hostSortMode = nextSort,
            )
        }
    }

    fun loadConfiguration(rawJson: String) {
        try {
            val decoded = DashboardConfiguration.decode(rawJson)
            val now = clockMillis()
            _uiState.update { state ->
                buildUiState(
                    configuration = decoded,
                    snapshots = currentSnapshots,
                    policy = state.policy,
                    nowMillis = now,
                    settingsVisible = state.settingsVisible,
                    statusMessage = "Loaded dashboard \"${decoded.title}\".",
                    hostSearchQuery = state.hostSearchQuery,
                    attentionOnly = state.attentionOnly,
                    hostSortMode = state.hostSortMode,
                )
            }
        } catch (e: Exception) {
            _uiState.update { it.copy(statusMessage = e.message ?: "Could not load configuration.") }
        }
    }

    fun applySnapshots(snapshots: List<WidgetSnapshot>) {
        currentSnapshots = snapshots
        val now = clockMillis()
        _uiState.update { state ->
            buildUiState(
                configuration = state.configuration,
                snapshots = snapshots,
                policy = state.policy,
                nowMillis = now,
                settingsVisible = state.settingsVisible,
                statusMessage = state.statusMessage,
                hostSearchQuery = state.hostSearchQuery,
                attentionOnly = state.attentionOnly,
                hostSortMode = state.hostSortMode,
            )
        }
    }

    private fun updateConfiguration(transform: (DashboardConfiguration) -> DashboardConfiguration) {
        val now = clockMillis()
        _uiState.update { state ->
            val updated = transform(state.configuration).validated()
            buildUiState(
                configuration = updated,
                snapshots = currentSnapshots,
                policy = state.policy,
                nowMillis = now,
                settingsVisible = state.settingsVisible,
                statusMessage = state.statusMessage,
                hostSearchQuery = state.hostSearchQuery,
                attentionOnly = state.attentionOnly,
                hostSortMode = state.hostSortMode,
            )
        }
    }

    companion object {
        fun buildUiState(
            configuration: DashboardConfiguration,
            snapshots: List<WidgetSnapshot>,
            policy: DashboardViewEditPolicy,
            nowMillis: Long,
            settingsVisible: Boolean = false,
            statusMessage: String? = null,
            hostSearchQuery: String = "",
            attentionOnly: Boolean = false,
            hostSortMode: HostSortMode = HostSortMode.DEFAULT,
        ): DashboardUiState {
            val snapshotsById = snapshots.associateBy { it.id }
            val snapshotsByFamily = LinkedHashMap<WidgetConfig.Family, WidgetSnapshot>(snapshots.size)
            for (snap in snapshots) {
                if (snap.config.family !in snapshotsByFamily) {
                    snapshotsByFamily[snap.config.family] = snap
                }
            }
            val cardsById = configuration.cards.associateBy { it.id }
            val filterActive = hostSearchQuery.isNotBlank() || attentionOnly || hostSortMode != HostSortMode.DEFAULT
            val allHosts = mutableListOf<com.miradita.companion.contract.HostSnapshot>()
            val seenHostIds = HashSet<String>()

            val resolvedSections = configuration.orderedSections.map { section ->
                val resolvedCards = section.cardIDs.mapNotNull { cardId ->
                    val card = cardsById[cardId] ?: return@mapNotNull null
                    val rawSnapshot = matchSnapshot(card, snapshotsById, snapshotsByFamily)
                    val snapshot = if (rawSnapshot != null && rawSnapshot.resolvedValue is WidgetValue.Metrics) {
                        val rawHosts = (rawSnapshot.resolvedValue).hosts
                        for (host in rawHosts) {
                            if (seenHostIds.add(host.id)) {
                                allHosts.add(host)
                            }
                        }
                        if (filterActive) {
                            val filtered = FleetTriage.filterAndSort(
                                hosts = rawHosts,
                                query = hostSearchQuery,
                                attentionOnly = attentionOnly,
                                sortMode = hostSortMode,
                            )
                            rawSnapshot.copy(value = WidgetValue.Metrics(filtered))
                        } else {
                            rawSnapshot
                        }
                    } else {
                        rawSnapshot
                    }
                    val resolvedTitle = card.title?.takeIf { it.isNotBlank() }
                        ?: snapshot?.config?.title
                        ?: card.id.replaceFirstChar { it.uppercase() }
                    val isStale = snapshot?.isStale(nowMillis) ?: true
                    ResolvedCardState(
                        card = card,
                        title = resolvedTitle,
                        snapshot = snapshot,
                        isStale = isStale,
                    )
                }
                ResolvedSectionState(
                    id = section.id,
                    title = section.title,
                    cards = resolvedCards,
                )
            }

            return DashboardUiState(
                configuration = configuration,
                sections = resolvedSections,
                policy = policy,
                settingsVisible = settingsVisible,
                statusMessage = statusMessage,
                lastEvaluatedMillis = nowMillis,
                fleetSummary = FleetTriage.summarize(allHosts),
                hostSearchQuery = hostSearchQuery,
                attentionOnly = attentionOnly,
                hostSortMode = hostSortMode,
            )
        }

        private fun matchSnapshot(
            card: DashboardConfiguration.Card,
            snapshotsById: Map<String, WidgetSnapshot>,
            snapshotsByFamily: Map<WidgetConfig.Family, WidgetSnapshot>,
        ): WidgetSnapshot? {
            snapshotsById[card.id]?.let { return it }
            val expectedFamily = when (card.type) {
                "hosts" -> WidgetConfig.Family.METRICS
                "statistics" -> WidgetConfig.Family.STATISTICS
                "list" -> WidgetConfig.Family.LIST
                "health" -> WidgetConfig.Family.HEALTH
                "gauges" -> WidgetConfig.Family.GAUGES
                "hostChart", "timeSeries" -> WidgetConfig.Family.TIME_SERIES
                else -> WidgetConfig.Family.UNSUPPORTED
            }
            val matched = snapshotsByFamily[expectedFamily] ?: return null
            if (matched.resolvedValue is WidgetValue.Statistics && card.binding.fieldKeys != null) {
                val selected = card.selectStatistics((matched.resolvedValue).items)
                return matched.copy(value = WidgetValue.Statistics(selected))
            }
            return matched
        }
    }
}
