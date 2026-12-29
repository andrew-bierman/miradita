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
)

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
        ): DashboardUiState {
            val snapshotsById = snapshots.associateBy { it.id }
            val cardsById = configuration.cards.associateBy { it.id }

            val resolvedSections = configuration.orderedSections.map { section ->
                val resolvedCards = section.cardIDs.mapNotNull { cardId ->
                    val card = cardsById[cardId] ?: return@mapNotNull null
                    val snapshot = matchSnapshot(card, snapshotsById, snapshots)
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
            )
        }

        private fun matchSnapshot(
            card: DashboardConfiguration.Card,
            snapshotsById: Map<String, WidgetSnapshot>,
            snapshots: List<WidgetSnapshot>,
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
            val matched = snapshots.firstOrNull { it.config.family == expectedFamily } ?: return null
            if (matched.resolvedValue is WidgetValue.Statistics && card.binding.fieldKeys != null) {
                val selected = card.selectStatistics((matched.resolvedValue).items)
                return matched.copy(value = WidgetValue.Statistics(selected))
            }
            return matched
        }
    }
}
