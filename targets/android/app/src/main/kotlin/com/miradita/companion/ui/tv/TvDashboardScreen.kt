package com.miradita.companion.ui.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Button
import androidx.tv.material3.Card
import androidx.tv.material3.CardDefaults
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.OutlinedButton
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import com.miradita.companion.contract.VisualDensity
import com.miradita.companion.ui.components.WidgetCardBody
import com.miradita.companion.ui.components.WidgetCardHeader
import com.miradita.companion.ui.state.DashboardUiState
import com.miradita.companion.ui.state.HostSortMode
import com.miradita.companion.ui.state.SAMPLE_DATA_NOTICE
import com.miradita.companion.ui.state.ResolvedCardState
import kotlin.math.roundToInt

/**
 * Android TV / Google TV Compose for TV layout with D-pad focus navigation.
 * Preserves Miradita's passive View mode (no chrome while idle) vs deliberate
 * Edit / Settings mode toggled via Back/Menu or Settings.
 */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TvDashboardScreen(
    state: DashboardUiState,
    onToggleEdit: () -> Unit,
    onDoneEdit: () -> Unit,
    onOpenSettings: () -> Unit,
    onCloseSettings: () -> Unit,
    onSetColumns: (Int) -> Unit,
    onSetVisualDensity: (VisualDensity) -> Unit,
    onToggleAttentionOnly: () -> Unit = {},
    onCycleHostSortMode: () -> Unit = {},
) {
    BackHandler(enabled = state.policy.handlesRootExitCommand) {
        onToggleEdit()
    }

    val spacing = when (state.configuration.resolvedVisualDensity) {
        VisualDensity.COMPACT -> 12.dp
        VisualDensity.STANDARD -> 16.dp
        VisualDensity.COMFORTABLE -> 22.dp
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .padding(horizontal = 36.dp, vertical = 24.dp),
    ) {
        Column(
            modifier = Modifier.fillMaxSize(),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            if (state.policy.showsNavigationToolbar) {
                TvToolbar(
                    title = state.configuration.title,
                    columns = state.configuration.columns,
                    density = state.configuration.resolvedVisualDensity,
                    attentionOnly = state.attentionOnly,
                    sortMode = state.hostSortMode,
                    exposesLayoutControls = state.policy.exposesLayoutControls,
                    exposesDone = state.policy.exposesDoneAction,
                    onDoneEdit = onDoneEdit,
                    onOpenSettings = onOpenSettings,
                    onSetColumns = onSetColumns,
                    onSetVisualDensity = onSetVisualDensity,
                    onToggleAttentionOnly = onToggleAttentionOnly,
                    onCycleHostSortMode = onCycleHostSortMode,
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = SAMPLE_DATA_NOTICE,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (state.fleetSummary.totalHosts > 0) {
                    val summary = state.fleetSummary
                    val peakCpu = summary.peakCpu?.let { "${it.roundToInt()}% CPU" } ?: "CPU --"
                    Text(
                        text = "${summary.upCount}/${summary.totalHosts} Up · ${summary.attentionCount} Attention · Peak $peakCpu",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            LazyVerticalGrid(
                columns = GridCells.Fixed(state.configuration.columns.coerceIn(1, 4)),
                contentPadding = PaddingValues(vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(spacing),
                horizontalArrangement = Arrangement.spacedBy(spacing),
                modifier = Modifier.fillMaxSize(),
            ) {
                state.sections.forEach { section ->
                    if (state.sections.size > 1) {
                        item(span = { GridItemSpan(maxLineSpan) }) {
                            Text(
                                text = section.title,
                                style = MaterialTheme.typography.titleLarge,
                                color = MaterialTheme.colorScheme.onBackground,
                                modifier = Modifier.padding(top = 8.dp, bottom = 4.dp),
                            )
                        }
                    }
                    items(section.cards, key = { it.card.id }) { cardState ->
                        TvWidgetCard(
                            cardState = cardState,
                            showConfigurationNotices = state.policy.showsConfigurationNotices,
                            onClick = {
                                if (state.policy.cardsInteractive) {
                                    onOpenSettings()
                                }
                            },
                        )
                    }
                }
            }
        }

        if (state.settingsVisible) {
            TvSettingsOverlay(onClose = onCloseSettings)
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TvToolbar(
    title: String,
    columns: Int,
    density: VisualDensity,
    attentionOnly: Boolean,
    sortMode: HostSortMode,
    exposesLayoutControls: Boolean,
    exposesDone: Boolean,
    onDoneEdit: () -> Unit,
    onOpenSettings: () -> Unit,
    onSetColumns: (Int) -> Unit,
    onSetVisualDensity: (VisualDensity) -> Unit,
    onToggleAttentionOnly: () -> Unit,
    onCycleHostSortMode: () -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            style = MaterialTheme.typography.headlineSmall,
            color = MaterialTheme.colorScheme.onBackground,
        )

        Row(
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (exposesLayoutControls) {
                OutlinedButton(onClick = onToggleAttentionOnly) {
                    Text(if (attentionOnly) "[Attention]" else "Attention")
                }
                OutlinedButton(onClick = onCycleHostSortMode) {
                    Text("Sort: ${sortMode.title}")
                }
                (2..4).forEach { count ->
                    OutlinedButton(onClick = { onSetColumns(count) }) {
                        Text(if (columns == count) "[$count col]" else "$count col")
                    }
                }
                VisualDensity.entries.forEach { item ->
                    OutlinedButton(onClick = { onSetVisualDensity(item) }) {
                        Text(if (density == item) "[${item.title}]" else item.title)
                    }
                }
            }
            OutlinedButton(onClick = onOpenSettings) {
                Text("Settings")
            }
            if (exposesDone) {
                Button(onClick = onDoneEdit) {
                    Text("Done")
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TvWidgetCard(
    cardState: ResolvedCardState,
    showConfigurationNotices: Boolean,
    onClick: () -> Unit,
) {
    Card(
        onClick = onClick,
        colors = CardDefaults.colors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = MaterialTheme.colorScheme.onSurface,
        ),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            WidgetCardHeader(
                title = cardState.title,
                issue = cardState.snapshot?.resolvedIssue,
                isStale = cardState.isStale,
            )
            WidgetCardBody(cardState = cardState)
            if (showConfigurationNotices) {
                cardState.card.notice?.takeIf { it.isNotBlank() }?.let { notice ->
                    Text(
                        text = notice,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TvSettingsOverlay(onClose: () -> Unit) {
    BackHandler(onBack = onClose)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background.copy(alpha = 0.92f)),
        contentAlignment = Alignment.Center,
    ) {
        Surface(
            modifier = Modifier
                .fillMaxWidth(0.55f)
                .padding(24.dp),
        ) {
            Column(
                modifier = Modifier.padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Text(
                    text = "Settings",
                    style = MaterialTheme.typography.headlineSmall,
                )
                Text(
                    text = "Source connections are not implemented yet. This build does not connect to any server or ask for credentials.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Button(onClick = onClose) {
                    Text("Close")
                }
            }
        }
    }
}
