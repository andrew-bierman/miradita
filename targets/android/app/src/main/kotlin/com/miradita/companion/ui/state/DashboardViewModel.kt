package com.miradita.companion.ui.state

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.miradita.companion.contract.DashboardAppearance
import com.miradita.companion.contract.DashboardConfiguration
import com.miradita.companion.contract.VisualDensity
import com.miradita.companion.contract.WidgetConfig
import com.miradita.companion.contract.WidgetFixtures
import com.miradita.companion.contract.WidgetSnapshot
import com.miradita.companion.contract.WidgetValue
import com.miradita.companion.security.AuthMethod
import com.miradita.companion.security.InMemoryOriginCredentialStore
import com.miradita.companion.security.OriginCredentialStore
import com.miradita.companion.security.SourceAuthorizationReference
import com.miradita.companion.security.SourceAuthorizationService
import com.miradita.companion.security.SourceCredential
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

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
    val credentialState: SourceAuthorizationService.State = SourceAuthorizationService.State.MISSING,
    val configuredOrigin: String? = null,
    val statusMessage: String? = null,
    val lastEvaluatedMillis: Long = 0L,
)

class DashboardViewModel(
    credentialStore: OriginCredentialStore = InMemoryOriginCredentialStore(),
    private val clockMillis: () -> Long = { System.currentTimeMillis() },
) : ViewModel() {

    private val authService = SourceAuthorizationService(credentialStore)
    private var activeReference: SourceAuthorizationReference? = null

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
                    credentialState = state.credentialState,
                    configuredOrigin = state.configuredOrigin,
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
                credentialState = state.credentialState,
                configuredOrigin = state.configuredOrigin,
                statusMessage = state.statusMessage,
            )
        }
    }

    fun saveOriginCredential(
        rawOrigin: String,
        method: AuthMethod,
        username: String,
        secret: String,
        remember: Boolean,
    ) {
        viewModelScope.launch {
            try {
                val reference = SourceAuthorizationReference.create(rawOrigin.trim(), method)
                val credential = SourceCredential(method = method, username = username.trim(), secret = secret)
                authService.save(credential, reference, remember = remember)
                activeReference = reference
                val authState = authService.state(reference)
                _uiState.update {
                    it.copy(
                        credentialState = authState,
                        configuredOrigin = reference.origin,
                        statusMessage = if (remember) {
                            "Saved origin credentials to Android Keystore."
                        } else {
                            "Stored session-only credentials in memory."
                        },
                    )
                }
            } catch (e: Exception) {
                _uiState.update {
                    it.copy(statusMessage = e.message ?: "Could not save credentials.")
                }
            }
        }
    }

    fun forgetOriginCredential() {
        val reference = activeReference ?: return
        viewModelScope.launch {
            try {
                authService.forget(reference)
                val authState = authService.state(reference)
                _uiState.update {
                    it.copy(
                        credentialState = authState,
                        configuredOrigin = null,
                        statusMessage = "Forgot credentials for ${reference.origin}.",
                    )
                }
                activeReference = null
            } catch (e: Exception) {
                _uiState.update {
                    it.copy(statusMessage = e.message ?: "Could not forget credentials.")
                }
            }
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
                credentialState = state.credentialState,
                configuredOrigin = state.configuredOrigin,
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
            credentialState: SourceAuthorizationService.State = SourceAuthorizationService.State.MISSING,
            configuredOrigin: String? = null,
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
                credentialState = credentialState,
                configuredOrigin = configuredOrigin,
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
