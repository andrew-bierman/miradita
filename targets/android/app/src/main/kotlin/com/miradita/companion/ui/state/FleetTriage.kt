package com.miradita.companion.ui.state

import com.miradita.companion.contract.HostSnapshot
import com.miradita.companion.contract.HostState
import com.miradita.companion.contract.TimeSeriesPoint
import java.util.Locale
import kotlin.math.roundToInt

enum class MetricSeverity {
    HEALTHY,
    WARNING,
    CRITICAL,
    UNKNOWN,
}

enum class HostSortMode(val title: String) {
    DEFAULT("Default"),
    ATTENTION("Attention"),
    CPU("CPU"),
    MEMORY("Memory"),
    DISK("Disk"),
    ;

    fun next(): HostSortMode {
        val values = entries
        return values[(ordinal + 1) % values.size]
    }
}

data class FleetSummary(
    val totalHosts: Int,
    val upCount: Int,
    val downCount: Int,
    val attentionCount: Int,
    val peakCpu: Double?,
    val peakMemory: Double?,
) {
    companion object {
        val EMPTY = FleetSummary(
            totalHosts = 0,
            upCount = 0,
            downCount = 0,
            attentionCount = 0,
            peakCpu = null,
            peakMemory = null,
        )
    }
}

data class TimeSeriesSummary(
    val min: Double,
    val max: Double,
    val avg: Double,
    val latest: Double,
    val sampleCount: Int,
    val segments: List<List<TimeSeriesPoint>>,
)

object FleetTriage {
    const val WARNING_THRESHOLD_PERCENT = 75.0
    const val CRITICAL_THRESHOLD_PERCENT = 90.0

    fun metricSeverity(value: Double?): MetricSeverity {
        if (value == null || !value.isFinite()) return MetricSeverity.UNKNOWN
        return when {
            value >= CRITICAL_THRESHOLD_PERCENT -> MetricSeverity.CRITICAL
            value >= WARNING_THRESHOLD_PERCENT -> MetricSeverity.WARNING
            else -> MetricSeverity.HEALTHY
        }
    }

    fun needsAttention(host: HostSnapshot): Boolean {
        if (host.state != HostState.UP) return true
        return metricSeverity(host.cpu) == MetricSeverity.WARNING ||
            metricSeverity(host.cpu) == MetricSeverity.CRITICAL ||
            metricSeverity(host.memory) == MetricSeverity.WARNING ||
            metricSeverity(host.memory) == MetricSeverity.CRITICAL ||
            metricSeverity(host.disk) == MetricSeverity.WARNING ||
            metricSeverity(host.disk) == MetricSeverity.CRITICAL
    }

    fun attentionPriority(host: HostSnapshot): Int {
        if (host.state == HostState.DOWN) return 4
        if (host.state != HostState.UP) return 3
        val severities = listOf(
            metricSeverity(host.cpu),
            metricSeverity(host.memory),
            metricSeverity(host.disk),
        )
        return when {
            MetricSeverity.CRITICAL in severities -> 2
            MetricSeverity.WARNING in severities -> 1
            else -> 0
        }
    }

    private fun peakUtilization(host: HostSnapshot): Double {
        var peak = Double.NEGATIVE_INFINITY
        host.cpu?.takeIf { it.isFinite() }?.let { if (it > peak) peak = it }
        host.memory?.takeIf { it.isFinite() }?.let { if (it > peak) peak = it }
        host.disk?.takeIf { it.isFinite() }?.let { if (it > peak) peak = it }
        return peak
    }

    /**
     * Computes fleet KPIs in a single pass across all hosts.
     */
    fun summarize(hosts: List<HostSnapshot>): FleetSummary {
        if (hosts.isEmpty()) return FleetSummary.EMPTY
        var upCount = 0
        var downCount = 0
        var attentionCount = 0
        var peakCpu: Double? = null
        var peakMemory: Double? = null

        for (host in hosts) {
            when (host.state) {
                HostState.UP -> upCount += 1
                HostState.DOWN -> downCount += 1
                else -> Unit
            }
            if (needsAttention(host)) {
                attentionCount += 1
            }
            host.cpu?.takeIf { it.isFinite() }?.let { cpu ->
                val current = peakCpu
                if (current == null || cpu > current) peakCpu = cpu
            }
            host.memory?.takeIf { it.isFinite() }?.let { mem ->
                val current = peakMemory
                if (current == null || mem > current) peakMemory = mem
            }
        }

        return FleetSummary(
            totalHosts = hosts.size,
            upCount = upCount,
            downCount = downCount,
            attentionCount = attentionCount,
            peakCpu = peakCpu,
            peakMemory = peakMemory,
        )
    }

    /**
     * Filters and stably sorts hosts by search query, attention status, and metric priority.
     * Non-finite or missing metric values always sort after valid measurements.
     */
    fun filterAndSort(
        hosts: List<HostSnapshot>,
        query: String = "",
        attentionOnly: Boolean = false,
        sortMode: HostSortMode = HostSortMode.DEFAULT,
    ): List<HostSnapshot> {
        if (hosts.isEmpty()) return emptyList()
        val trimmedQuery = query.trim().lowercase(Locale.ROOT)
        val filtered = if (trimmedQuery.isEmpty() && !attentionOnly) {
            hosts
        } else {
            hosts.filter { host ->
                val matchesAttention = !attentionOnly || needsAttention(host)
                val matchesQuery = trimmedQuery.isEmpty() ||
                    host.name.lowercase(Locale.ROOT).contains(trimmedQuery) ||
                    host.status.lowercase(Locale.ROOT).contains(trimmedQuery)
                matchesAttention && matchesQuery
            }
        }

        if (sortMode == HostSortMode.DEFAULT || filtered.size <= 1) {
            return filtered
        }

        return filtered.withIndex()
            .sortedWith { a, b ->
                when (sortMode) {
                    HostSortMode.DEFAULT -> a.index.compareTo(b.index)
                    HostSortMode.ATTENTION -> {
                        val prioCmp = attentionPriority(b.value).compareTo(attentionPriority(a.value))
                        if (prioCmp != 0) {
                            prioCmp
                        } else {
                            val peakA = peakUtilization(a.value)
                            val peakB = peakUtilization(b.value)
                            val peakCmp = peakB.compareTo(peakA)
                            if (peakCmp != 0) peakCmp else a.index.compareTo(b.index)
                        }
                    }
                    HostSortMode.CPU -> compareOptionalMetricDesc(a.value.cpu, b.value.cpu, a.index, b.index)
                    HostSortMode.MEMORY -> compareOptionalMetricDesc(a.value.memory, b.value.memory, a.index, b.index)
                    HostSortMode.DISK -> compareOptionalMetricDesc(a.value.disk, b.value.disk, a.index, b.index)
                }
            }
            .map { it.value }
    }

    private fun compareOptionalMetricDesc(a: Double?, b: Double?, indexA: Int, indexB: Int): Int {
        val aVal = a?.takeIf { it.isFinite() }
        val bVal = b?.takeIf { it.isFinite() }
        if (aVal != null && bVal != null && aVal != bVal) {
            return bVal.compareTo(aVal)
        }
        if ((aVal != null) != (bVal != null)) {
            return if (aVal != null) -1 else 1
        }
        return indexA.compareTo(indexB)
    }

    /**
     * Formats network throughput cleanly for mobile and 10-foot displays.
     */
    fun formatThroughput(bytesPerSecond: Double?): String? {
        if (bytesPerSecond == null || !bytesPerSecond.isFinite() || bytesPerSecond < 0.0) return null
        return when {
            bytesPerSecond < 1_024.0 -> "${bytesPerSecond.roundToInt()} B/s"
            bytesPerSecond < 1_048_576.0 -> String.format(Locale.US, "%.1f KB/s", bytesPerSecond / 1_024.0)
            bytesPerSecond < 1_073_741_824.0 -> String.format(Locale.US, "%.1f MB/s", bytesPerSecond / 1_048_576.0)
            else -> String.format(Locale.US, "%.2f GB/s", bytesPerSecond / 1_073_741_824.0)
        }
    }

    /**
     * Computes single-pass time-series statistics and splits disconnected segments
     * (never bridging across missing gaps or non-finite samples).
     */
    fun summarizeTimeSeries(points: List<TimeSeriesPoint>): TimeSeriesSummary? {
        if (points.isEmpty()) return null
        var minVal = Double.POSITIVE_INFINITY
        var maxVal = Double.NEGATIVE_INFINITY
        var sum = 0.0
        var latest = 0.0
        var count = 0

        val segments = mutableListOf<MutableList<TimeSeriesPoint>>()
        var activeSegmentId: Int? = null
        var currentRun: MutableList<TimeSeriesPoint>? = null

        for (pt in points) {
            if (!pt.value.isFinite()) {
                activeSegmentId = null
                currentRun = null
                continue
            }
            if (pt.value < minVal) minVal = pt.value
            if (pt.value > maxVal) maxVal = pt.value
            sum += pt.value
            latest = pt.value
            count += 1

            if (currentRun == null || activeSegmentId != pt.segment) {
                currentRun = mutableListOf()
                segments.add(currentRun)
                activeSegmentId = pt.segment
            }
            currentRun.add(pt)
        }

        if (count == 0) return null
        return TimeSeriesSummary(
            min = minVal,
            max = maxVal,
            avg = sum / count,
            latest = latest,
            sampleCount = count,
            segments = segments,
        )
    }
}
