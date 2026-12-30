package com.miradita.companion.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Error
import androidx.compose.material.icons.filled.Help
import androidx.compose.material.icons.filled.PauseCircle
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.miradita.companion.contract.Density
import com.miradita.companion.contract.HealthState
import com.miradita.companion.contract.HostSnapshot
import com.miradita.companion.contract.HostState
import com.miradita.companion.contract.Statistic
import com.miradita.companion.contract.StatisticValue
import com.miradita.companion.contract.TimeSeriesItem
import com.miradita.companion.contract.WidgetIssue
import com.miradita.companion.contract.WidgetValue
import com.miradita.companion.ui.state.FleetTriage
import com.miradita.companion.ui.state.MetricSeverity
import com.miradita.companion.ui.state.ResolvedCardState
import kotlin.math.roundToInt

@Composable
fun MiraditaWidgetCard(
    cardState: ResolvedCardState,
    showConfigurationNotices: Boolean,
    modifier: Modifier = Modifier,
) {
    val padding = when (cardState.card.presentationDensity) {
        Density.COMPACT -> 12.dp
        Density.STANDARD -> 16.dp
        Density.DETAILED -> 20.dp
    }

    Card(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surface,
        ),
    ) {
        Column(
            modifier = Modifier.padding(padding),
            verticalArrangement = Arrangement.spacedBy(8.dp),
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

@Composable
fun WidgetCardHeader(
    title: String,
    issue: WidgetIssue?,
    isStale: Boolean,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = title,
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        when {
            issue == WidgetIssue.AUTHENTICATION -> {
                Text(
                    text = "Auth required",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
            issue == WidgetIssue.UNAVAILABLE -> {
                Text(
                    text = "Unavailable",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.error,
                )
            }
            issue == WidgetIssue.UNSUPPORTED -> {
                Text(
                    text = "Unsupported",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            isStale -> {
                Text(
                    text = "Stale",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
fun WidgetCardBody(cardState: ResolvedCardState) {
    val snapshot = cardState.snapshot
    if (snapshot == null) {
        Text(
            text = "Waiting for source \"${cardState.card.binding.source}\"",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        return
    }

    when (val value = snapshot.resolvedValue) {
        is WidgetValue.Metrics -> HostMetricsContent(hosts = value.hosts)
        is WidgetValue.Statistics -> StatisticsContent(items = value.items)
        is WidgetValue.StatusList -> StatusListContent(items = value.items)
        is WidgetValue.Health -> HealthContent(items = value.items)
        is WidgetValue.Gauges -> GaugesContent(items = value.items)
        is WidgetValue.TimeSeries -> TimeSeriesContent(items = value.items)
        is WidgetValue.Unsupported -> Text(
            text = value.reason,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun severityColor(severity: MetricSeverity): Color = when (severity) {
    MetricSeverity.HEALTHY -> Color(0xFF22C55E)
    MetricSeverity.WARNING -> Color(0xFFF59E0B)
    MetricSeverity.CRITICAL -> Color(0xFFEF4444)
    MetricSeverity.UNKNOWN -> MaterialTheme.colorScheme.onSurfaceVariant
}

@Composable
private fun HostMetricBar(
    label: String,
    percent: Double?,
    modifier: Modifier = Modifier,
) {
    val severity = FleetTriage.metricSeverity(percent)
    val barColor = severityColor(severity)
    val validPercent = percent?.takeIf { it.isFinite() }
    val fraction = ((validPercent ?: 0.0) / 100.0).coerceIn(0.0, 1.0).toFloat()

    Column(
        modifier = modifier,
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(
                text = validPercent?.let { "${it.roundToInt()}%" } ?: "--",
                style = MaterialTheme.typography.labelSmall,
                fontWeight = FontWeight.SemiBold,
                color = if (severity == MetricSeverity.WARNING || severity == MetricSeverity.CRITICAL) {
                    barColor
                } else {
                    MaterialTheme.colorScheme.onSurface
                },
            )
        }
        LinearProgressIndicator(
            progress = { fraction },
            color = barColor,
            trackColor = MaterialTheme.colorScheme.surfaceVariant,
            modifier = Modifier
                .fillMaxWidth()
                .height(4.dp)
                .clip(RoundedCornerShape(2.dp)),
        )
    }
}

@Composable
private fun HostMetricsContent(hosts: List<HostSnapshot>) {
    if (hosts.isEmpty()) {
        Text(
            text = "No matching hosts reported",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        return
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        hosts.forEach { host ->
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.weight(1f),
                    ) {
                        val (icon, tint) = when (host.state) {
                            HostState.UP -> Icons.Filled.CheckCircle to Color(0xFF22C55E)
                            HostState.DOWN -> Icons.Filled.Error to Color(0xFFEF4444)
                            HostState.PAUSED -> Icons.Filled.PauseCircle to Color(0xFFF59E0B)
                            HostState.PENDING -> Icons.Filled.Schedule to Color(0xFF3B82F6)
                            HostState.UNKNOWN -> Icons.Filled.Help to MaterialTheme.colorScheme.onSurfaceVariant
                        }
                        Icon(
                            imageVector = icon,
                            contentDescription = host.state.title,
                            tint = tint,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            text = host.name,
                            style = MaterialTheme.typography.bodyMedium,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    val metaParts = buildList {
                        host.disk?.takeIf { it.isFinite() }?.let { add("Disk ${it.roundToInt()}%") }
                        FleetTriage.formatThroughput(host.bytesPerSecond)?.let { add(it) }
                    }
                    if (metaParts.isNotEmpty()) {
                        Text(
                            text = metaParts.joinToString(" · "),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                        )
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    HostMetricBar(label = "CPU", percent = host.cpu, modifier = Modifier.weight(1f))
                    HostMetricBar(label = "MEM", percent = host.memory, modifier = Modifier.weight(1f))
                }
            }
        }
    }
}

@Composable
private fun StatisticsContent(items: List<Statistic>) {
    if (items.isEmpty()) {
        Text(
            text = "No statistics available",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        return
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items.forEach { stat ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stat.label,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                val formatted = if (stat.value == StatisticValue.Missing || stat.unit.isBlank()) {
                    stat.value.displayText
                } else {
                    "${stat.value.displayText} ${stat.unit}"
                }
                Text(
                    text = formatted,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = if (stat.value == StatisticValue.Missing) {
                        MaterialTheme.colorScheme.onSurfaceVariant
                    } else {
                        MaterialTheme.colorScheme.onSurface
                    },
                )
            }
        }
    }
}

@Composable
private fun StatusListContent(items: List<com.miradita.companion.contract.StatusItem>) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items.forEach { item ->
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = item.title,
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.Medium,
                    )
                    if (item.detail.isNotBlank()) {
                        Text(
                            text = item.detail,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Text(
                    text = item.state,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
        }
    }
}

@Composable
private fun HealthContent(items: List<com.miradita.companion.contract.HealthItem>) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items.forEach { item ->
            val (icon, tint) = when (item.state) {
                HealthState.HEALTHY -> Icons.Filled.CheckCircle to Color(0xFF22C55E)
                HealthState.WARNING -> Icons.Filled.Warning to Color(0xFFF59E0B)
                HealthState.CRITICAL -> Icons.Filled.Error to Color(0xFFEF4444)
                HealthState.UNKNOWN -> Icons.Filled.Help to MaterialTheme.colorScheme.onSurfaceVariant
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = item.state.name,
                    tint = tint,
                    modifier = Modifier.size(18.dp),
                )
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = item.title,
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.Medium,
                    )
                    if (item.detail.isNotBlank()) {
                        Text(
                            text = item.detail,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun GaugesContent(items: List<com.miradita.companion.contract.GaugeItem>) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.forEach { gauge ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = gauge.title,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    val valueLabel = gauge.finiteValue?.let { v ->
                        "${v.roundToInt()}${gauge.unit}"
                    } ?: "Unavailable"
                    Text(
                        text = valueLabel,
                        style = MaterialTheme.typography.bodySmall,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
                val fraction = gauge.fraction?.toFloat()
                if (fraction != null) {
                    LinearProgressIndicator(
                        progress = { fraction },
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(6.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun TimeSeriesContent(items: List<TimeSeriesItem>) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.forEach { series ->
            val summary = remember(series.points) { FleetTriage.summarizeTimeSeries(series.points) }
            val lineColor = MaterialTheme.colorScheme.primary
            val unitSuffix = if (series.unit.isNotBlank()) series.unit else ""

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = if (series.unit.isNotBlank()) "${series.title} (${series.unit})" else series.title,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (summary != null) {
                    Text(
                        text = "${summary.latest.roundToInt()}$unitSuffix",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                    )
                }
            }

            if (summary != null && summary.sampleCount >= 2) {
                val span = (summary.max - summary.min).takeIf { it > 0.0 } ?: 1.0
                val strokePath = remember { Path() }
                val fillPath = remember { Path() }
                val fillBrush = remember(lineColor) {
                    Brush.verticalGradient(
                        colors = listOf(lineColor.copy(alpha = 0.24f), lineColor.copy(alpha = 0.0f)),
                    )
                }

                Canvas(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(52.dp),
                ) {
                    val totalPoints = summary.sampleCount
                    var globalIndex = 0
                    var lastX = 0f
                    var lastY = size.height / 2f

                    for (segment in summary.segments) {
                        if (segment.isEmpty()) continue
                        strokePath.reset()
                        fillPath.reset()
                        var firstSegX = 0f
                        var lastSegX = 0f

                        segment.forEachIndexed { segIdx, pt ->
                            val x = (globalIndex.toFloat() / (totalPoints - 1)) * size.width
                            val normalized = if (summary.max == summary.min) {
                                0.5f
                            } else {
                                ((pt.value - summary.min) / span).toFloat()
                            }
                            val y = size.height - (normalized * (size.height - 8f)) - 4f
                            if (segIdx == 0) {
                                strokePath.moveTo(x, y)
                                fillPath.moveTo(x, size.height)
                                fillPath.lineTo(x, y)
                                firstSegX = x
                            } else {
                                strokePath.lineTo(x, y)
                                fillPath.lineTo(x, y)
                            }
                            lastSegX = x
                            lastX = x
                            lastY = y
                            globalIndex += 1
                        }

                        if (segment.size >= 2) {
                            fillPath.lineTo(lastSegX, size.height)
                            fillPath.lineTo(firstSegX, size.height)
                            fillPath.close()
                            drawPath(path = fillPath, brush = fillBrush)
                            drawPath(
                                path = strokePath,
                                color = lineColor,
                                style = Stroke(width = 4f, cap = StrokeCap.Round),
                            )
                        }
                    }

                    drawCircle(
                        color = lineColor,
                        radius = 5.5f,
                        center = Offset(lastX, lastY),
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = "Min ${summary.min.roundToInt()}$unitSuffix",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        text = "Avg ${summary.avg.roundToInt()}$unitSuffix",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Text(
                        text = "Peak ${summary.max.roundToInt()}$unitSuffix",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            } else {
                Spacer(modifier = Modifier.height(4.dp))
                Text(
                    text = "Insufficient samples",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}
