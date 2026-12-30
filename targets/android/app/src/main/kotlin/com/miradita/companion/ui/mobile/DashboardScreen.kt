package com.miradita.companion.ui.mobile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Done
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.miradita.companion.contract.DashboardAppearance
import com.miradita.companion.contract.VisualDensity
import com.miradita.companion.ui.components.MiraditaWidgetCard
import com.miradita.companion.ui.state.DashboardUiState
import com.miradita.companion.ui.state.FleetSummary
import com.miradita.companion.ui.state.HostSortMode
import com.miradita.companion.ui.state.SAMPLE_DATA_NOTICE
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DashboardScreen(
    state: DashboardUiState,
    onToggleEdit: () -> Unit,
    onDoneEdit: () -> Unit,
    onOpenSettings: () -> Unit,
    onCloseSettings: () -> Unit,
    onSetColumns: (Int) -> Unit,
    onSetVisualDensity: (VisualDensity) -> Unit,
    onSetAppearance: (DashboardAppearance) -> Unit,
    onToggleAttentionOnly: () -> Unit = {},
    onCycleHostSortMode: () -> Unit = {},
    onClearHostFilters: () -> Unit = {},
) {
    val spacing = when (state.configuration.resolvedVisualDensity) {
        VisualDensity.COMPACT -> 8.dp
        VisualDensity.STANDARD -> 12.dp
        VisualDensity.COMFORTABLE -> 16.dp
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                title = { Text(text = state.configuration.title) },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
                actions = {
                    if (state.policy.exposesEditAction) {
                        IconButton(onClick = onToggleEdit) {
                            Icon(Icons.Filled.Edit, contentDescription = "Edit dashboard")
                        }
                    }
                    if (state.policy.exposesDoneAction) {
                        IconButton(onClick = onDoneEdit) {
                            Icon(Icons.Filled.Done, contentDescription = "Done editing")
                        }
                    }
                    if (state.policy.exposesSettingsAction) {
                        IconButton(onClick = onOpenSettings) {
                            Icon(Icons.Filled.Settings, contentDescription = "Settings")
                        }
                    }
                },
            )
        },
    ) { innerPadding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding),
        ) {
            Text(
                text = SAMPLE_DATA_NOTICE,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            if (state.fleetSummary.totalHosts > 0) {
                FleetKpiStrip(
                    summary = state.fleetSummary,
                    attentionOnly = state.attentionOnly,
                    sortMode = state.hostSortMode,
                    hasActiveFilter = state.hasActiveHostFilter,
                    onToggleAttentionOnly = onToggleAttentionOnly,
                    onCycleHostSortMode = onCycleHostSortMode,
                    onClearHostFilters = onClearHostFilters,
                )
            }
            if (state.policy.exposesLayoutControls) {
                EditLayoutBar(
                    columns = state.configuration.columns,
                    density = state.configuration.resolvedVisualDensity,
                    appearance = state.configuration.resolvedAppearance,
                    onSetColumns = onSetColumns,
                    onSetVisualDensity = onSetVisualDensity,
                    onSetAppearance = onSetAppearance,
                )
            }

            LazyVerticalGrid(
                columns = GridCells.Fixed(state.configuration.columns.coerceIn(1, 4)),
                contentPadding = PaddingValues(spacing),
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
                                modifier = Modifier.padding(top = 8.dp, bottom = 4.dp),
                            )
                        }
                    }
                    items(section.cards, key = { it.card.id }) { cardState ->
                        MiraditaWidgetCard(
                            cardState = cardState,
                            showConfigurationNotices = state.policy.showsConfigurationNotices,
                        )
                    }
                }
            }
        }
    }

    if (state.settingsVisible) {
        ModalBottomSheet(onDismissRequest = onCloseSettings) {
            SettingsSheetContent(onClose = onCloseSettings)
        }
    }
}

@Composable
private fun FleetKpiStrip(
    summary: FleetSummary,
    attentionOnly: Boolean,
    sortMode: HostSortMode,
    hasActiveFilter: Boolean,
    onToggleAttentionOnly: () -> Unit,
    onCycleHostSortMode: () -> Unit,
    onClearHostFilters: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Surface(
            shape = RoundedCornerShape(12.dp),
            color = MaterialTheme.colorScheme.surface,
            tonalElevation = 1.dp,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                KpiCell(label = "Online", value = "${summary.upCount}/${summary.totalHosts}")
                KpiCell(label = "Attention", value = "${summary.attentionCount}")
                KpiCell(
                    label = "Peak CPU",
                    value = summary.peakCpu?.let { "${it.roundToInt()}%" } ?: "--",
                )
                KpiCell(
                    label = "Peak Mem",
                    value = summary.peakMemory?.let { "${it.roundToInt()}%" } ?: "--",
                )
            }
        }
        if (summary.totalHosts > 1 || hasActiveFilter) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(
                    selected = attentionOnly,
                    onClick = onToggleAttentionOnly,
                    label = {
                        val label = if (summary.attentionCount > 0) {
                            "Attention (${summary.attentionCount})"
                        } else {
                            "Attention"
                        }
                        Text(label)
                    },
                )
                FilterChip(
                    selected = sortMode != HostSortMode.DEFAULT,
                    onClick = onCycleHostSortMode,
                    label = { Text("Sort: ${sortMode.title}") },
                )
                if (hasActiveFilter) {
                    FilterChip(
                        selected = false,
                        onClick = onClearHostFilters,
                        label = { Text("Reset") },
                    )
                }
            }
        }
    }
}

@Composable
private fun KpiCell(label: String, value: String) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(
            text = label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(
            text = value,
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurface,
        )
    }
}

@Composable
private fun EditLayoutBar(
    columns: Int,
    density: VisualDensity,
    appearance: DashboardAppearance,
    onSetColumns: (Int) -> Unit,
    onSetVisualDensity: (VisualDensity) -> Unit,
    onSetAppearance: (DashboardAppearance) -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text("Layout", style = MaterialTheme.typography.labelLarge)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            (1..3).forEach { count ->
                FilterChip(
                    selected = columns == count,
                    onClick = { onSetColumns(count) },
                    label = { Text("${count}col") },
                )
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            VisualDensity.entries.forEach { item ->
                FilterChip(
                    selected = density == item,
                    onClick = { onSetVisualDensity(item) },
                    label = { Text(item.title) },
                )
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            DashboardAppearance.Background.entries.forEach { bg ->
                FilterChip(
                    selected = appearance.background == bg,
                    onClick = { onSetAppearance(appearance.copy(background = bg)) },
                    label = { Text(bg.title) },
                )
            }
        }
    }
}

@Composable
private fun SettingsSheetContent(onClose: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Settings", style = MaterialTheme.typography.titleLarge)
        Text(
            text = "Source connections are not implemented yet. This build does not connect to any server or ask for credentials.",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        OutlinedButton(
            onClick = onClose,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Text("Close")
        }

        Spacer(modifier = Modifier.height(16.dp))
    }
}
